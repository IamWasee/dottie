import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { AnthropicStreamReader, streamedGeminiEvents } from "../src/anthropicStream";
import { anthropicProvider, answerWithProvider, geminiUsageMetadata } from "../src/chatCompletions";
import worker from "../src/index";
import type { Env } from "../src/index";
import { chatAnswer, fakeFetch, imagePart, jsonAnswer, makeEnv, pngBase64 } from "./helpers";

/**
 * A screen step's moves passed on one at a time as Claude writes them
 * ("streamMoves"), so the first click happens before the answer is done.
 */

beforeEach(() => {
  vi.spyOn(console, "warn").mockImplementation(() => {});
  vi.spyOn(console, "log").mockImplementation(() => {});
});

afterEach(() => {
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

const line = (event: Record<string, unknown>) => `event: ${String(event.type)}\ndata: ${JSON.stringify(event)}\n\n`;

/** Claude's stream for an answer with these blocks (text or tool_use), the tool arguments cut into two deltas. */
function claudeStreamText(blocks: Array<{ text?: string; tool?: { id: string; name: string; input: Record<string, unknown> } }>, stopReason = "tool_use"): string {
  let text = line({ type: "message_start", message: { usage: { input_tokens: 1200, cache_read_input_tokens: 0, output_tokens: 1 } } });
  blocks.forEach((block, index) => {
    if (block.text !== undefined) {
      text += line({ type: "content_block_start", index, content_block: { type: "text", text: "" } });
      text += line({ type: "content_block_delta", index, delta: { type: "text_delta", text: block.text.slice(0, 3) } });
      text += line({ type: "content_block_delta", index, delta: { type: "text_delta", text: block.text.slice(3) } });
    } else if (block.tool) {
      const argumentsJSON = JSON.stringify(block.tool.input);
      const half = Math.floor(argumentsJSON.length / 2);
      text += line({ type: "content_block_start", index, content_block: { type: "tool_use", id: block.tool.id, name: block.tool.name, input: {} } });
      text += line({ type: "content_block_delta", index, delta: { type: "input_json_delta", partial_json: argumentsJSON.slice(0, half) } });
      text += line({ type: "content_block_delta", index, delta: { type: "input_json_delta", partial_json: argumentsJSON.slice(half) } });
    }
    text += line({ type: "content_block_stop", index });
  });
  text += line({ type: "message_delta", delta: { stop_reason: stopReason }, usage: { output_tokens: 80 } });
  text += line({ type: "message_stop" });
  return text;
}

/** A body that hands its text over in these pieces, like a network would. */
function piecesStream(pieces: string[]): ReadableStream<Uint8Array> {
  const encoder = new TextEncoder();
  let nextPiece = 0;
  return new ReadableStream<Uint8Array>({
    pull(controller) {
      if (nextPiece >= pieces.length) {
        controller.close();
        return;
      }
      controller.enqueue(encoder.encode(pieces[nextPiece]));
      nextPiece += 1;
    },
  });
}

/** Cuts text into pieces of this many characters. */
function cut(text: string, size: number): string[] {
  const pieces: string[] = [];
  for (let start = 0; start < text.length; start += size) pieces.push(text.slice(start, start + size));
  return pieces;
}

/** Every "data:" event of a server-sent events body, parsed. */
async function events(response: Response | ReadableStream<Uint8Array>): Promise<any[]> {
  const text = await new Response(response instanceof Response ? response.body : response).text();
  return text.split(/\r?\n/).filter((eventLine) => eventLine.startsWith("data:")).map((eventLine) => JSON.parse(eventLine.slice(5).trim()));
}

const clickMove = { id: "toolu_1", name: "click", input: { label: "Search", box_2d: [10, 20, 30, 40] } };
const typeMove = { id: "toolu_2", name: "type_text", input: { text: "cats", press_enter: true } };

describe("reading Claude's stream", () => {
  it("hands back each block when it ends, however the text is cut", () => {
    const streamText = claudeStreamText([{ text: "Searching now." }, { tool: clickMove }, { tool: typeMove }]);
    for (const pieceSize of [1, 7, 64, streamText.length]) {
      const reader = new AnthropicStreamReader();
      const blocks = [...cut(streamText, pieceSize).flatMap((piece) => reader.feed(piece)), ...reader.finish()];
      expect(blocks).toEqual([
        { type: "text", text: "Searching now." },
        { type: "tool_use", id: "toolu_1", name: "click", input: clickMove.input },
        { type: "tool_use", id: "toolu_2", name: "type_text", input: typeMove.input },
      ]);
      expect(reader.usage).toEqual({ input_tokens: 1200, cache_read_input_tokens: 0, output_tokens: 80 });
      expect(reader.stopReason).toBe("tool_use");
    }
  });

  it("finishes a block only at its stop, not before", () => {
    const reader = new AnthropicStreamReader();
    expect(reader.feed(line({ type: "content_block_start", index: 0, content_block: { type: "tool_use", id: "a", name: "click" } }))).toEqual([]);
    expect(reader.feed(line({ type: "content_block_delta", index: 0, delta: { type: "input_json_delta", partial_json: "{\"label\":\"Go\"}" } }))).toEqual([]);
    expect(reader.feed(line({ type: "content_block_stop", index: 0 }))).toEqual([{ type: "tool_use", id: "a", name: "click", input: { label: "Go" } }]);
  });

  it("reads lines that end with CRLF and a last line with no newline", () => {
    const reader = new AnthropicStreamReader();
    const text = `data: ${JSON.stringify({ type: "content_block_start", index: 0, content_block: { type: "text", text: "Hi" } })}\r\n`
      + `data: ${JSON.stringify({ type: "content_block_stop", index: 0 })}`;
    expect(reader.feed(text)).toEqual([]);
    expect(reader.finish()).toEqual([{ type: "text", text: "Hi" }]);
    expect(reader.finish()).toEqual([]);
  });

  it("skips lines that aren't events and events it can't read", () => {
    const reader = new AnthropicStreamReader();
    const blocks = reader.feed([
      "event: ping", ": a comment", "data: not json", "data: 5", "data: null", `data: ${JSON.stringify({ type: "ping" })}`,
      `data: ${JSON.stringify({ type: "content_block_delta", index: 9, delta: { type: "text_delta", text: "lost" } })}`,
      `data: ${JSON.stringify({ type: "content_block_stop", index: 9 })}`,
      `data: ${JSON.stringify({ type: "content_block_stop" })}`,
      "",
    ].join("\n"));
    expect(blocks).toEqual([]);
    expect(reader.errorMessage).toBeUndefined();
  });

  it("leaves out empty text, thinking and tool calls with no name", () => {
    const reader = new AnthropicStreamReader();
    const blocks = reader.feed([
      line({ type: "content_block_start", index: 0, content_block: { type: "text", text: "" } }),
      line({ type: "content_block_stop", index: 0 }),
      line({ type: "content_block_start", index: 1, content_block: { type: "thinking", thinking: "" } }),
      line({ type: "content_block_delta", index: 1, delta: { type: "thinking_delta", thinking: "hmm" } }),
      line({ type: "content_block_stop", index: 1 }),
      line({ type: "content_block_start", index: 2, content_block: { type: "tool_use", id: "x" } }),
      line({ type: "content_block_stop", index: 2 }),
      line({ type: "content_block_start", index: 3, content_block: {} }),
      line({ type: "content_block_stop", index: 3 }),
      line({ type: "content_block_start", index: 4 }),
      line({ type: "content_block_delta", index: 4 }),
      line({ type: "content_block_stop", index: 4 }),
    ].join(""));
    expect(blocks).toEqual([]);
  });

  it("gives a move with broken arguments none, so the app can say so", () => {
    const reader = new AnthropicStreamReader();
    const blocks = reader.feed([
      line({ type: "content_block_start", index: 0, content_block: { type: "tool_use", id: "b", name: "scroll" } }),
      line({ type: "content_block_delta", index: 0, delta: { type: "input_json_delta", partial_json: "{\"direction\":" } }),
      line({ type: "content_block_stop", index: 0 }),
      line({ type: "content_block_start", index: 1, content_block: { type: "tool_use", id: "c", name: "wait" } }),
      line({ type: "content_block_stop", index: 1 }),
    ].join(""));
    expect(blocks).toEqual([
      { type: "tool_use", id: "b", name: "scroll", input: {} },
      { type: "tool_use", id: "c", name: "wait", input: {} },
    ]);
  });

  it("notes Claude's error event, with or without a message", () => {
    const reader = new AnthropicStreamReader();
    reader.feed(line({ type: "error", error: { type: "overloaded_error", message: "Overloaded" } }));
    expect(reader.errorMessage).toBe("Overloaded");
    const quietReader = new AnthropicStreamReader();
    quietReader.feed(line({ type: "error" }));
    expect(quietReader.errorMessage).toBe("Claude's stream failed");
  });

  it("keeps usage and the stop reason from message_start and message_delta, even when they say nothing", () => {
    const reader = new AnthropicStreamReader();
    reader.feed(line({ type: "message_start" }) + line({ type: "message_start", message: {} }) + line({ type: "message_delta", delta: {} }));
    expect(reader.usage).toEqual({});
    expect(reader.stopReason).toBeUndefined();
    expect(reader.answer([])).toEqual({ content: [], usage: {}, stop_reason: undefined });
  });
});

describe("Claude's stream as Gemini events", () => {
  const settings = {
    eventForBlock: (answer: Record<string, unknown>) => ({ block: (answer.content as unknown[])[0] }),
    closingEvent: (answer: Record<string, unknown>) => ({ closing: answer.usage, stop: answer.stop_reason }),
  };

  it("sends one event per finished block, then the closing event", async () => {
    const streamText = claudeStreamText([{ tool: clickMove }, { tool: typeMove }]);
    const sent = await events(streamedGeminiEvents(piecesStream(cut(streamText, 50)), settings));
    expect(sent).toEqual([
      { block: { type: "tool_use", id: "toolu_1", name: "click", input: clickMove.input } },
      { block: { type: "tool_use", id: "toolu_2", name: "type_text", input: typeMove.input } },
      { closing: { input_tokens: 1200, cache_read_input_tokens: 0, output_tokens: 80 }, stop: "tool_use" },
    ]);
  });

  it("sends nothing for a block the caller skips", async () => {
    const skipping = { ...settings, eventForBlock: () => undefined };
    const sent = await events(streamedGeminiEvents(piecesStream([claudeStreamText([{ tool: clickMove }])]), skipping));
    expect(sent).toHaveLength(1);
    expect(sent[0].stop).toBe("tool_use");
  });

  it("still closes, with what was written, when the stream breaks off", async () => {
    const firstMoveOnly = claudeStreamText([{ tool: clickMove }]).split("event: message_delta")[0];
    let pulls = 0;
    const breaking = new ReadableStream<Uint8Array>({
      pull(controller) {
        pulls += 1;
        if (pulls === 1) controller.enqueue(new TextEncoder().encode(firstMoveOnly));
        else controller.error(new Error("connection reset"));
      },
    });
    const sent = await events(streamedGeminiEvents(breaking, settings));
    expect(sent).toEqual([
      { block: { type: "tool_use", id: "toolu_1", name: "click", input: clickMove.input } },
      { closing: { input_tokens: 1200, cache_read_input_tokens: 0, output_tokens: 1 }, stop: undefined },
    ]);
  });

  it("logs Claude's error event and still closes", async () => {
    const warn = vi.spyOn(console, "warn").mockImplementation(() => {});
    const sent = await events(streamedGeminiEvents(piecesStream([line({ type: "error", error: { message: "Overloaded" } })]), settings));
    expect(sent).toHaveLength(1);
    expect(warn.mock.calls.some(([message]) => String(message).includes("Overloaded"))).toBe(true);
  });

  it("stops Claude's stream when the app stops reading", async () => {
    let cancelledWith: unknown;
    const upstream = new ReadableStream<Uint8Array>({
      pull(controller) {
        controller.enqueue(new TextEncoder().encode(line({ type: "ping" })));
      },
      cancel(reason) {
        cancelledWith = reason;
      },
    });
    const stream = streamedGeminiEvents(upstream, settings);
    const reader = stream.getReader();
    await reader.cancel("job stopped");
    expect(cancelledWith).toBe("job stopped");
  });
});

describe("usage in Gemini's words", () => {
  it("counts cache reads and writes apart only when there are some", () => {
    expect(geminiUsageMetadata(undefined)).toEqual({ promptTokenCount: 0, candidatesTokenCount: 0, totalTokenCount: 0 });
    expect(geminiUsageMetadata({ prompt_tokens: 10, completion_tokens: 2, total_tokens: 12, cache_read_tokens: 4, cache_write_tokens: 3 }))
      .toEqual({ promptTokenCount: 10, candidatesTokenCount: 2, totalTokenCount: 12, cachedContentTokenCount: 4, cacheWriteTokenCount: 3 });
  });
});

describe("streamed screen steps through /chat", () => {
  const screenshotTurn = () => ({ role: "user", parts: [imagePart(pngBase64(1440, 900)), { text: "next step?" }] });
  const streamedClaude = (blocks: Parameters<typeof claudeStreamText>[0]) =>
    new Response(piecesStream(cut(claudeStreamText(blocks), 40)), { status: 200, headers: { "content-type": "text/event-stream" } });

  function callChat(body: unknown, env: Partial<Env> = {}) {
    return worker.fetch(new Request("https://worker.test/chat", { method: "POST", body: JSON.stringify(body) }), makeEnv(env));
  }

  it("passes each of Claude's moves on as its own event, boxes turned back into box_2d, usage last", async () => {
    const calls = fakeFetch([["anthropic.com", () => streamedClaude([{ text: "On it." }, { tool: { id: "t1", name: "click", input: { label: "Search", box_px: [144, 90, 288, 180] } } }, { tool: typeMove }])]]);
    const tools = [{ functionDeclarations: [{ name: "click", parameters: { type: "object", properties: { box_2d: { type: "array" } } } }] }];
    const response = await callChat({ provider: "screen", streamMoves: true, contents: [screenshotTurn()], tools }, { ANTHROPIC_API_KEY: "claude" });
    expect(response.status).toBe(200);
    expect(response.headers.get("content-type")).toBe("text/event-stream");
    expect(calls[0].json.stream).toBe(true);
    expect(calls[0].json.streamMoves).toBeUndefined();
    const sent = await events(response);
    expect(sent).toHaveLength(4);
    expect(sent[0].candidates[0].content.parts).toEqual([{ text: "On it." }]);
    expect(sent[0].usageMetadata).toBeUndefined();
    const click = sent[1].candidates[0].content.parts[0].functionCall;
    expect(click.name).toBe("click");
    expect(click.id).toBe("t1");
    expect(click.args.box_2d).toEqual([100, 100, 200, 200]);
    expect(sent[2].candidates[0].content.parts[0].functionCall).toMatchObject({ name: "type_text", args: typeMove.input });
    expect(sent[3].candidates[0].content.parts).toEqual([]);
    expect(sent[3].candidates[0].finishReason).toBe("STOP");
    expect(sent[3].usageMetadata).toMatchObject({ promptTokenCount: 1200, candidatesTokenCount: 80 });
    expect(sent[3].dottieUsage).toMatchObject({ provider: "claude", model: "claude-haiku-5-5", inputTokens: 1200, outputTokens: 80 });
    expect(sent[3].modelVersion).toBe("claude/claude-haiku-5-5");
  });

  it("says MAX_TOKENS when Claude ran out of room", async () => {
    const maxTokensStream = claudeStreamText([{ tool: clickMove }], "max_tokens");
    fakeFetch([["anthropic.com", () => new Response(piecesStream([maxTokensStream]), { status: 200 })]]);
    const sent = await events(await callChat({ provider: "screen", streamMoves: true, contents: [screenshotTurn()] }, { ANTHROPIC_API_KEY: "claude" }));
    expect(sent[sent.length - 1].candidates[0].finishReason).toBe("MAX_TOKENS");
  });

  it("answers whole, as before, when the step didn't ask for streamed moves", async () => {
    const calls = fakeFetch([["anthropic.com", () => jsonAnswer({ content: [{ type: "tool_use", id: "t", name: "click", input: { label: "Go" } }], stop_reason: "tool_use", usage: { input_tokens: 5, output_tokens: 2 } })]]);
    const response = await callChat({ provider: "screen", contents: [screenshotTurn()] }, { ANTHROPIC_API_KEY: "claude" });
    expect(calls[0].json.stream).toBe(false);
    const sent = await events(response);
    expect(sent).toHaveLength(1);
    expect(sent[0].candidates[0].content.parts[0].functionCall.name).toBe("click");
  });

  it("never streams for anything but a screen step", async () => {
    const calls = fakeFetch([["anthropic.com", () => jsonAnswer({ content: [{ type: "text", text: "hi" }], usage: { input_tokens: 5, output_tokens: 2 } })]]);
    await (await callChat({ provider: "request", streamMoves: true, contents: [{ role: "user", parts: [{ text: "hi" }] }] }, { ANTHROPIC_API_KEY: "claude" })).text();
    expect(calls[0].json.stream).toBe(false);
    expect(calls[0].json.streamMoves).toBeUndefined();
  });

  it("asks GLM whole even when streamed moves were asked for", async () => {
    const calls = fakeFetch([["z.ai", () => chatAnswer({ role: "assistant", content: "click Notes" })]]);
    const response = await callChat({ provider: "screen", streamMoves: true, contents: [screenshotTurn()] }, { ZAI_API_KEY: "zai", SCREEN_PROVIDER_ORDER: "glm" });
    expect(response.status).toBe(200);
    expect(calls[0].json.stream).toBe(false);
    expect((await events(response))[0].candidates[0].content.parts[0].text).toBe("click Notes");
  });

  it("goes on to the next model when Claude turns the streamed step down", async () => {
    let asked = 0;
    fakeFetch([["anthropic.com", () => {
      asked += 1;
      return asked === 1 ? new Response("overloaded", { status: 529 }) : streamedClaude([{ tool: clickMove }]);
    }]]);
    const response = await callChat({ provider: "screen", streamMoves: true, contents: [screenshotTurn()] }, { ANTHROPIC_API_KEY: "claude", ANTHROPIC_MODELS: "claude-haiku-5-5,claude-sonnet-5-5" });
    const sent = await events(response);
    expect(asked).toBe(2);
    expect(sent[sent.length - 1].dottieUsage.model).toBe("claude-sonnet-5-5");
  });

  it("answers whole when the provider's stream has no body to read", async () => {
    const bodyless = { ...anthropicProvider("claude") };
    vi.stubGlobal("fetch", async () => {
      const answer = jsonAnswer({ content: [{ type: "text", text: "whole" }], usage: { input_tokens: 1, output_tokens: 1 } });
      Object.defineProperty(answer, "body", { value: null });
      return answer;
    });
    const response = await answerWithProvider(bodyless, { contents: [{ role: "user", parts: [{ text: "hi" }] }] }, true, { streamsMoves: true });
    expect((await events(response!))[0].candidates[0].content.parts[0].text).toBe("whole");
  });

  it("only streams when the answer is streamed at all", async () => {
    const calls = fakeFetch([["anthropic.com", () => jsonAnswer({ content: [{ type: "text", text: "plain" }], usage: { input_tokens: 1, output_tokens: 1 } })]]);
    const response = await answerWithProvider(anthropicProvider("claude"), { contents: [{ role: "user", parts: [{ text: "hi" }] }] }, false, { streamsMoves: true });
    expect(calls[0].json.stream).toBe(false);
    expect((await response!.json<any>()).candidates[0].content.parts[0].text).toBe("plain");
  });
});
