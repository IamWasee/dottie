/**
 * Claude's streamed answer, passed on one finished move at a time. A screen
 * step that asks for `"streamMoves": true` gets each of Claude's content
 * blocks (a move, or words) as its own Gemini event the moment the block
 * ends, so the app makes the first move while Claude is still writing the
 * next one. The last event carries the answer's usage and cost.
 *
 * Claude's stream (https://docs.anthropic.com/en/api/messages-streaming) is
 * server-sent events: message_start (input usage), content_block_start,
 * content_block_delta (text_delta or input_json_delta), content_block_stop,
 * message_delta (stop reason, output usage) and message_stop.
 */

type AnthropicBlock = Record<string, unknown>;
type AnthropicUsage = Record<string, number>;

/** One content block while it is being written. */
interface BlockBeingWritten {
  type: string;
  id?: string;
  name?: string;
  text: string;
  inputJSON: string;
}

/**
 * Reads Claude's stream text as it arrives and hands back each content
 * block once it's finished. Pure, so it can be fed in any pieces.
 */
export class AnthropicStreamReader {
  private leftoverText = "";
  private readonly blocksBeingWritten = new Map<number, BlockBeingWritten>();
  /** Claude's usage so far: input from message_start, output from message_delta. */
  readonly usage: AnthropicUsage = {};
  stopReason: string | undefined;
  /** Claude said the stream failed (an "error" event), with its message. */
  errorMessage: string | undefined;

  /** Adds the next piece of the stream; returns the blocks it finished, in order. */
  feed(text: string): AnthropicBlock[] {
    this.leftoverText += text;
    const lines = this.leftoverText.split(/\r?\n/);
    // The last piece may be half a line: kept for the next feed.
    this.leftoverText = lines.pop() ?? "";
    const finishedBlocks: AnthropicBlock[] = [];
    for (const line of lines) {
      const finishedBlock = this.readLine(line);
      if (finishedBlock) finishedBlocks.push(finishedBlock);
    }
    return finishedBlocks;
  }

  /** The stream ended: a last line with no newline after it is read too. */
  finish(): AnthropicBlock[] {
    const lastLine = this.leftoverText;
    this.leftoverText = "";
    const finishedBlock = this.readLine(lastLine);
    return finishedBlock ? [finishedBlock] : [];
  }

  /** Claude's whole answer so far as a Messages answer with these blocks. */
  answer(blocks: AnthropicBlock[]): Record<string, unknown> {
    return { content: blocks, usage: { ...this.usage }, stop_reason: this.stopReason };
  }

  private readLine(line: string): AnthropicBlock | undefined {
    if (!line.startsWith("data:")) return undefined;
    let event: Record<string, unknown>;
    try {
      const parsed = JSON.parse(line.slice("data:".length).trim());
      if (!parsed || typeof parsed !== "object") return undefined;
      event = parsed as Record<string, unknown>;
    } catch {
      return undefined;
    }
    const blockIndex = typeof event.index === "number" ? event.index : -1;
    switch (event.type) {
      case "message_start": {
        const message = (event.message ?? {}) as { usage?: AnthropicUsage };
        Object.assign(this.usage, message.usage ?? {});
        return undefined;
      }
      case "content_block_start": {
        const block = (event.content_block ?? {}) as AnthropicBlock;
        this.blocksBeingWritten.set(blockIndex, {
          type: typeof block.type === "string" ? block.type : "",
          id: typeof block.id === "string" ? block.id : undefined,
          name: typeof block.name === "string" ? block.name : undefined,
          text: typeof block.text === "string" ? block.text : "",
          inputJSON: "",
        });
        return undefined;
      }
      case "content_block_delta": {
        const blockBeingWritten = this.blocksBeingWritten.get(blockIndex);
        const delta = (event.delta ?? {}) as Record<string, unknown>;
        if (!blockBeingWritten) return undefined;
        if (delta.type === "text_delta" && typeof delta.text === "string") blockBeingWritten.text += delta.text;
        if (delta.type === "input_json_delta" && typeof delta.partial_json === "string") blockBeingWritten.inputJSON += delta.partial_json;
        return undefined;
      }
      case "content_block_stop": {
        const blockBeingWritten = this.blocksBeingWritten.get(blockIndex);
        this.blocksBeingWritten.delete(blockIndex);
        return blockBeingWritten ? finishedBlock(blockBeingWritten) : undefined;
      }
      case "message_delta": {
        const delta = (event.delta ?? {}) as { stop_reason?: unknown };
        if (typeof delta.stop_reason === "string") this.stopReason = delta.stop_reason;
        Object.assign(this.usage, (event.usage ?? {}) as AnthropicUsage);
        return undefined;
      }
      case "error": {
        const error = (event.error ?? {}) as { message?: unknown };
        this.errorMessage = typeof error.message === "string" ? error.message : "Claude's stream failed";
        return undefined;
      }
      default:
        return undefined;
    }
  }
}

/** A finished block in the shape Claude's non-streamed answer has. Text and tool calls only; thinking is left out. */
function finishedBlock(blockBeingWritten: BlockBeingWritten): AnthropicBlock | undefined {
  if (blockBeingWritten.type === "text") {
    return blockBeingWritten.text ? { type: "text", text: blockBeingWritten.text } : undefined;
  }
  if (blockBeingWritten.type !== "tool_use" || !blockBeingWritten.name) return undefined;
  let input: unknown = {};
  try {
    input = JSON.parse(blockBeingWritten.inputJSON || "{}");
  } catch {
    // A move whose arguments came out broken still goes on, with none:
    // the app answers it with an error the model can fix next step.
    input = {};
  }
  return { type: "tool_use", id: blockBeingWritten.id, name: blockBeingWritten.name, input };
}

/** How each block and the end of the answer become the events the app reads. */
export interface StreamedAnswerSettings {
  /** One finished block (as a Claude answer with only that block) as a Gemini event, or undefined to send nothing for it. */
  eventForBlock: (anthropicAnswer: Record<string, unknown>) => Record<string, unknown> | undefined;
  /** The last event: usage, cost and why Claude stopped, from the whole answer's totals. */
  closingEvent: (anthropicAnswer: Record<string, unknown>) => Record<string, unknown>;
}

const encoder = new TextEncoder();

function serverSentEvent(event: Record<string, unknown>): Uint8Array {
  return encoder.encode(`data: ${JSON.stringify(event)}\r\n\r\n`);
}

/**
 * Claude's stream as Gemini events, one per finished block, then the
 * closing event. A stream that breaks off still ends with the closing
 * event, so what was written is used and what it cost is counted.
 */
export function streamedGeminiEvents(upstream: ReadableStream<Uint8Array>, settings: StreamedAnswerSettings): ReadableStream<Uint8Array> {
  const reader = new AnthropicStreamReader();
  const decoder = new TextDecoder();
  const upstreamReader = upstream.getReader();
  return new ReadableStream<Uint8Array>({
    async pull(controller) {
      // A pull must hand over something (or end the stream), or the
      // reader would wait for ever: keep reading Claude until a block ends.
      let sentSomething = false;
      while (!sentSomething) {
        let finishedBlocks: AnthropicBlock[];
        let streamEnded = false;
        try {
          const { done, value } = await upstreamReader.read();
          if (done) {
            finishedBlocks = [...reader.feed(decoder.decode()), ...reader.finish()];
            streamEnded = true;
          } else {
            finishedBlocks = reader.feed(decoder.decode(value, { stream: true }));
          }
        } catch (error) {
          console.warn(`[claude] the stream broke off: ${error}`);
          finishedBlocks = reader.finish();
          streamEnded = true;
        }
        for (const block of finishedBlocks) {
          const event = settings.eventForBlock(reader.answer([block]));
          if (!event) continue;
          controller.enqueue(serverSentEvent(event));
          sentSomething = true;
        }
        if (streamEnded) {
          if (reader.errorMessage) console.warn(`[claude] stream error: ${reader.errorMessage}`);
          controller.enqueue(serverSentEvent(settings.closingEvent(reader.answer([]))));
          controller.close();
          return;
        }
      }
    },
    cancel(reason) {
      // The app stopped reading (the job was stopped): Claude's stream stops too.
      return upstreamReader.cancel(reason);
    },
  });
}
