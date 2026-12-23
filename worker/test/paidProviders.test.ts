import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  ANTHROPIC_VERSION,
  DEFAULT_ANTHROPIC_ANSWER_TOKENS,
  fromAnthropicResponse,
  imageBlockFromDataURL,
  toAnthropicRequest,
} from "../src/anthropicMessages";
import {
  anthropicProvider,
  answerWithProvider,
  groqBrowserSearchTools,
  toChatRequest,
  withBuiltInTools,
  zaiProvider,
  DEFAULT_ANTHROPIC_MODELS,
  DEFAULT_ZAI_MODELS,
} from "../src/chatCompletions";
import worker, { paidProviders } from "../src/index";
import type { Env } from "../src/index";
import { chatAnswer, fakeFetch, imagePart, jsonAnswer, makeEnv, pngBase64, sseJSON } from "./helpers";

beforeEach(() => {
  vi.spyOn(console, "warn").mockImplementation(() => {});
});

afterEach(() => {
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

const userText = (text: string) => ({ role: "user", parts: [{ text }] });

/** A Messages API answer, as Claude sends it. */
function claudeAnswer(content: Array<Record<string, unknown>>, extra: Record<string, unknown> = {}) {
  return jsonAnswer({ type: "message", role: "assistant", content, stop_reason: "end_turn", usage: { input_tokens: 10, output_tokens: 4 }, ...extra });
}

function call(path: string, body: unknown, env: Partial<Env> = {}) {
  return worker.fetch(new Request(`https://worker.test${path}`, { method: "POST", body: JSON.stringify(body) }), makeEnv(env));
}

describe("imageBlockFromDataURL", () => {
  it("turns a base64 data URL into Claude's image block", () => {
    expect(imageBlockFromDataURL("data:image/png;base64,QUJD")).toEqual({ type: "image", source: { type: "base64", media_type: "image/png", data: "QUJD" } });
  });

  it("refuses anything that isn't a base64 data URL", () => {
    expect(imageBlockFromDataURL("https://example.com/a.png")).toBeUndefined();
    expect(imageBlockFromDataURL("data:image/png,raw")).toBeUndefined();
    expect(imageBlockFromDataURL(42)).toBeUndefined();
  });
});

describe("toAnthropicRequest", () => {
  it("puts the system text on its own and starts with the user", () => {
    const request = toAnthropicRequest({ messages: [{ role: "system", content: "Be brief." }, { role: "user", content: "hi" }] });
    expect(request.system).toEqual([{ type: "text", text: "Be brief.", cache_control: { type: "ephemeral" } }]);
    expect(request.messages).toEqual([{ role: "user", content: [{ type: "text", text: "hi" }] }]);
    expect(request.max_tokens).toBe(DEFAULT_ANTHROPIC_ANSWER_TOKENS);
  });

  it("caches the instructions after the tools, so a job's later steps pay a tenth for them", () => {
    const request = toAnthropicRequest({
      messages: [{ role: "system", content: "You run screen jobs." }, { role: "user", content: "step" }],
      tools: [{ type: "function", function: { name: "click", parameters: { type: "object", properties: {} } } }],
    });
    expect((request.system as any[])[0].cache_control).toEqual({ type: "ephemeral" });
    expect((request.tools as any[])[0].cache_control).toEqual({ type: "ephemeral" });
    expect(toAnthropicRequest({ messages: [{ role: "user", content: "hi" }] }).system).toBeUndefined();
  });

  it("marks the conversation before the newest turn for the cache when asked, and only then", () => {
    const messages = [
      { role: "user", content: "(earlier in this conversation, summarized)\nThe user is Wasee." },
      { role: "assistant", content: "Got it." },
      { role: "user", content: "what's my name?" },
    ];
    const cached = toAnthropicRequest({ messages }, { cacheConversation: true });
    const cachedMessages = cached.messages as Array<{ content: Array<Record<string, unknown>> }>;
    expect(cachedMessages[1].content[0].cache_control).toEqual({ type: "ephemeral" });
    expect(cachedMessages[0].content[0].cache_control).toBeUndefined();
    expect(cachedMessages[2].content[0].cache_control).toBeUndefined();
    const plain = toAnthropicRequest({ messages });
    expect(JSON.stringify(plain.messages)).not.toContain("cache_control");
    // A lone turn has no conversation before it to cache.
    const lone = toAnthropicRequest({ messages: [{ role: "user", content: "hi" }] }, { cacheConversation: true });
    expect(JSON.stringify(lone.messages)).not.toContain("cache_control");
  });

  it("marks the tool call before a tool result, so a request's later rounds read the conversation from the cache", () => {
    const request = toAnthropicRequest({
      messages: [
        { role: "user", content: "open notes" },
        { role: "assistant", content: null, tool_calls: [{ id: "call_1", function: { name: "quick_mac_action", arguments: "{}" } }] },
        { role: "tool", tool_call_id: "call_1", content: "{\"ok\":true}" },
      ],
    }, { cacheConversation: true });
    const requestMessages = request.messages as Array<{ content: Array<Record<string, unknown>> }>;
    expect(requestMessages[1].content[0].type).toBe("tool_use");
    expect(requestMessages[1].content[0].cache_control).toEqual({ type: "ephemeral" });
  });

  it("reads a system message given as parts", () => {
    const request = toAnthropicRequest({ messages: [{ role: "system", content: [{ type: "text", text: "rules" }] }, { role: "user", content: "x" }] });
    expect((request.system as any[])[0].text).toBe("rules");
  });

  it("adds a user turn when the conversation starts with the assistant or is empty", () => {
    expect((toAnthropicRequest({ messages: [{ role: "assistant", content: "hello" }] }).messages as any[])[0]).toEqual({ role: "user", content: [{ type: "text", text: "Go on." }] });
    expect((toAnthropicRequest({}).messages as any[])).toHaveLength(1);
  });

  it("turns pictures, tool calls and tool results into Claude's blocks", () => {
    const request = toAnthropicRequest({
      messages: [
        { role: "user", content: [{ type: "text", text: "look" }, { type: "image_url", image_url: { url: "data:image/jpeg;base64,AAAA" } }, { type: "image_url", image_url: { url: "https://x" } }] },
        { role: "assistant", content: "clicking", tool_calls: [{ id: "call_1", type: "function", function: { name: "click", arguments: '{"x":5}' } }, { function: {} }] },
        { role: "tool", tool_call_id: "call_1", content: '{"ok":true}' },
        { role: "user", content: "next" },
      ],
    });
    const messages = request.messages as any[];
    expect(messages[0].content[1]).toEqual({ type: "image", source: { type: "base64", media_type: "image/jpeg", data: "AAAA" } });
    expect(messages[0].content).toHaveLength(2);
    expect(messages[1].content).toEqual([{ type: "text", text: "clicking" }, { type: "tool_use", id: "call_1", name: "click", input: { x: 5 } }]);
    // The result and the next user text share one user turn, result first.
    expect(messages[2]).toEqual({ role: "user", content: [{ type: "tool_result", tool_use_id: "call_1", content: '{"ok":true}' }, { type: "text", text: "next" }] });
    expect(messages).toHaveLength(3);
  });

  it("keeps tool results first when text came before them in the same turn", () => {
    const request = toAnthropicRequest({
      messages: [
        { role: "user", content: "start" },
        { role: "assistant", content: null, tool_calls: [{ id: "a", function: { name: "f", arguments: "not json" } }] },
        { role: "user", content: "note" },
        { role: "tool", tool_call_id: "a", content: "" },
      ],
    });
    const messages = request.messages as any[];
    expect(messages[1].content[0].input).toEqual({});
    expect(messages[2].content.map((block: any) => block.type)).toEqual(["tool_result", "text"]);
    expect(messages[2].content[0].content).toBe("{}");
  });

  it("gives a tool call without an id one, and a call whose arguments aren't an object empty input", () => {
    const request = toAnthropicRequest({ messages: [{ role: "user", content: "go" }, { role: "assistant", tool_calls: [{ function: { name: "f", arguments: "[1]" } }] }, { role: "tool", content: [{ a: 1 }] }] });
    const messages = request.messages as any[];
    expect(messages[1].content[0].id).toMatch(/^call_/);
    expect(messages[1].content[0].input).toEqual({});
    expect(messages[2].content[0]).toMatchObject({ tool_use_id: "", content: '[{"a":1}]' });
  });

  it("carries tools, tool choice, answer size, temperature and JSON replies", () => {
    const base = { messages: [{ role: "user", content: "x" }], tools: [{ type: "function", function: { name: "click", description: "Click", parameters: { type: "object", properties: { x: { type: "number" } } } } }, { type: "function", function: { name: "bare" } }, { function: {} }] };
    const required = toAnthropicRequest({ ...base, tool_choice: "required", max_tokens: 99, temperature: 1.7, response_format: { type: "json_object" } });
    expect(required.tools).toEqual([
      { name: "click", description: "Click", input_schema: { type: "object", properties: { x: { type: "number" } } } },
      { name: "bare", description: "", input_schema: { type: "object", properties: {} }, cache_control: { type: "ephemeral" } },
    ]);
    expect(required.tool_choice).toEqual({ type: "any" });
    expect(required.max_tokens).toBe(99);
    expect(required.temperature).toBe(1);
    expect((required.system as any[])[0].text).toContain("only the JSON object");
    expect(toAnthropicRequest({ ...base, tool_choice: "none" }).tool_choice).toEqual({ type: "none" });
    expect(toAnthropicRequest({ ...base, tool_choice: "auto", temperature: -1 })).toMatchObject({ tool_choice: { type: "auto" }, temperature: 0 });
  });

  it("works end to end from a Gemini body with a picture and a tool", () => {
    const chatRequest = toChatRequest({
      systemInstruction: { parts: [{ text: "You run screen jobs." }] },
      contents: [{ role: "user", parts: [{ text: "open mail" }, imagePart(pngBase64(100, 50))] }],
      tools: [{ functionDeclarations: [{ name: "click", parameters: { type: "OBJECT", properties: { x: { type: "NUMBER" } } } }] }],
      toolConfig: { functionCallingConfig: { mode: "ANY" } },
    });
    const request = toAnthropicRequest(chatRequest);
    expect((request.system as any[])[0].text).toBe("You run screen jobs.");
    expect((request.messages as any[])[0].content.map((block: any) => block.type)).toEqual(["text", "image"]);
    expect((request.tools as any[])[0].input_schema.properties.x.type).toBe("number");
    expect(request.tool_choice).toEqual({ type: "any" });
  });
});

describe("fromAnthropicResponse", () => {
  it("turns text and tool use into a chat answer with usage", () => {
    const chat = fromAnthropicResponse({
      content: [{ type: "text", text: "On it." }, { type: "tool_use", id: "t1", name: "click", input: { x: 1 } }, { type: "thinking", thinking: "hm" }, { type: "tool_use", id: "t2", name: "noinput" }],
      stop_reason: "tool_use",
      usage: { input_tokens: 10, output_tokens: 5, cache_read_input_tokens: 3, cache_creation_input_tokens: 2 },
    }) as any;
    expect(chat.choices[0].message.content).toBe("On it.");
    expect(chat.choices[0].message.tool_calls).toEqual([
      { id: "t1", type: "function", function: { name: "click", arguments: '{"x":1}' } },
      { id: "t2", type: "function", function: { name: "noinput", arguments: "{}" } },
    ]);
    expect(chat.choices[0].finish_reason).toBe("stop");
    expect(chat.usage).toEqual({ prompt_tokens: 15, completion_tokens: 5, total_tokens: 20, cache_read_tokens: 3, cache_write_tokens: 2 });
  });

  it("marks a cut-off answer and copes with an empty one", () => {
    expect((fromAnthropicResponse({ content: [{ type: "text", text: "half" }], stop_reason: "max_tokens" }) as any).choices[0].finish_reason).toBe("length");
    const empty = fromAnthropicResponse({}) as any;
    expect(empty.choices[0].message).toEqual({ content: "" });
    expect(empty.usage.total_tokens).toBe(0);
  });
});

describe("anthropicProvider and zaiProvider", () => {
  it("default to Haiku and GLM-5.3-Flash, with thinking off", () => {
    const claude = anthropicProvider("k");
    expect(claude.textModels).toEqual([DEFAULT_ANTHROPIC_MODELS]);
    expect(claude.visionModels).toEqual(["claude-haiku-5-5"]);
    expect(claude.format).toBe("anthropic");
    expect(claude.usesPixelBoxes).toBe(true);
    expect(claude.extrasForModel("x")).toEqual({ thinking: { type: "disabled" } });
    const glm = zaiProvider("k");
    expect(glm.textModels).toEqual([DEFAULT_ZAI_MODELS]);
    expect(glm.apiURL).toContain("api.z.ai");
    expect(glm.format).toBeUndefined();
    expect(glm.extrasForModel("x")).toEqual({ thinking: { type: "disabled" } });
  });

  it("take model lists from settings", () => {
    expect(anthropicProvider("k", "a, b").textModels).toEqual(["a", "b"]);
    expect(zaiProvider("k", "g1,g2").visionModels).toEqual(["g1", "g2"]);
  });
});

describe("answerWithProvider with Claude", () => {
  it("asks the Messages API with Claude's headers and answers in Gemini's shape", async () => {
    const calls = fakeFetch([["api.anthropic.com", claudeAnswer([{ type: "text", text: "hello" }])]]);
    const response = await answerWithProvider(anthropicProvider("claude-key"), { contents: [userText("hi")] }, false);
    const gemini = (await response!.json()) as any;
    expect(gemini.candidates[0].content.parts[0].text).toBe("hello");
    expect(gemini.modelVersion).toBe("claude/claude-haiku-5-5");
    expect(gemini.usageMetadata).toMatchObject({ promptTokenCount: 10, candidatesTokenCount: 4 });
    expect(calls[0].url).toBe("https://api.anthropic.com/v1/messages");
    expect(calls[0].headers.get("x-api-key")).toBe("claude-key");
    expect(calls[0].headers.get("anthropic-version")).toBe(ANTHROPIC_VERSION);
    expect(calls[0].headers.get("authorization")).toBeNull();
    expect(calls[0].json).toMatchObject({ model: "claude-haiku-5-5", thinking: { type: "disabled" }, max_tokens: DEFAULT_ANTHROPIC_ANSWER_TOKENS });
    expect(calls[0].json.messages).toEqual([{ role: "user", content: [{ type: "text", text: "hi" }] }]);
  });

  it("turns Claude's tool use into a Gemini function call", async () => {
    fakeFetch([["api.anthropic.com", claudeAnswer([{ type: "tool_use", id: "t1", name: "open_app", input: { name: "Mail" } }])]]);
    const response = await answerWithProvider(anthropicProvider("k"), { contents: [userText("open mail")], tools: [{ functionDeclarations: [{ name: "open_app" }] }] }, true);
    const part = (await sseJSON(response!)).candidates[0].content.parts[0];
    expect(part.functionCall).toEqual({ name: "open_app", args: { name: "Mail" }, id: "t1" });
  });

  it("asks Claude for pixel boxes and turns them back into box_2d", async () => {
    const calls = fakeFetch([["api.anthropic.com", claudeAnswer([{ type: "text", text: '{"box_px":[10,20,30,40]}' }])]]);
    const body = {
      contents: [{ role: "user", parts: [{ text: 'Find it. Answer {"box_2d":[ymin,xmin,ymax,xmax]}' }, imagePart(pngBase64(100, 200))] }],
    };
    const response = await answerWithProvider(anthropicProvider("k"), body, false);
    expect(calls[0].bodyText).toContain("box_px");
    const text = ((await response!.json()) as any).candidates[0].content.parts[0].text;
    expect(JSON.parse(text).box_2d).toEqual([100, 100, 200, 300]);
  });

  it("tries again without thinking switched off after a 400", async () => {
    const calls = fakeFetch([["api.anthropic.com", (recorded) => (recorded.json.thinking ? new Response("no", { status: 400 }) : claudeAnswer([{ type: "text", text: "ok" }]))]]);
    const response = await answerWithProvider(anthropicProvider("k"), { contents: [userText("hi")] }, false);
    expect(((await response!.json()) as any).candidates[0].content.parts[0].text).toBe("ok");
    expect(calls).toHaveLength(2);
  });

  it("gives up when Claude answers with nothing usable", async () => {
    fakeFetch([["api.anthropic.com", claudeAnswer([])]]);
    expect(await answerWithProvider(anthropicProvider("k"), { contents: [userText("hi")] }, false)).toBeUndefined();
  });
});

describe("answerWithProvider with GLM", () => {
  it("asks Z.ai in the chat format with a bearer key and leaves boxes as asked", async () => {
    const calls = fakeFetch([["api.z.ai", chatAnswer({ content: '{"box_2d":[1,2,3,4]}' })]]);
    const body = { contents: [{ role: "user", parts: [{ text: "box_2d please" }, imagePart(pngBase64(10, 10))] }] };
    const response = await answerWithProvider(zaiProvider("zai-key"), body, false);
    expect(calls[0].headers.get("authorization")).toBe("Bearer zai-key");
    expect(calls[0].json).toMatchObject({ model: "glm-5.3-flash", thinking: { type: "disabled" } });
    expect(calls[0].bodyText).not.toContain("box_px");
    expect(((await response!.json()) as any).modelVersion).toBe("glm/glm-5.3-flash");
  });
});

describe("paidProviders", () => {
  const picture = { contents: [{ role: "user", parts: [{ text: "x" }, imagePart(pngBase64(10, 10))] }] };
  const text = { contents: [userText("x")] };

  it("is empty without paid keys", () => {
    expect(paidProviders(makeEnv(), text)).toEqual([]);
  });

  it("uses only Claude for pictures and Claude first for text", () => {
    const env = makeEnv({ ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z" });
    expect(paidProviders(env, picture).map((provider) => provider.name)).toEqual(["claude"]);
    expect(paidProviders(env, text).map((provider) => provider.name)).toEqual(["claude", "glm"]);
  });

  it("follows the order settings, skipping unknown and repeated names", () => {
    const env = makeEnv({ ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z", PICTURE_PROVIDER_ORDER: "Claude, jev, claude", TEXT_PROVIDER_ORDER: "glm" });
    expect(paidProviders(env, picture).map((provider) => provider.name)).toEqual(["claude"]);
    expect(paidProviders(env, text).map((provider) => provider.name)).toEqual(["glm"]);
  });

  it("uses only GLM for a helper's text turn, and follows HELPER_PROVIDER_ORDER", () => {
    const env = makeEnv({ ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z" });
    expect(paidProviders(env, text, true).map((provider) => provider.name)).toEqual(["glm"]);
    expect(paidProviders(env, picture, true).map((provider) => provider.name)).toEqual(["claude"]);
    const reordered = makeEnv({ ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z", HELPER_PROVIDER_ORDER: "claude", TEXT_PROVIDER_ORDER: "glm" });
    expect(paidProviders(reordered, text, true).map((provider) => provider.name)).toEqual(["claude"]);
  });

  it("uses only the providers with keys", () => {
    expect(paidProviders(makeEnv({ ZAI_API_KEY: "z" }), text).map((provider) => provider.name)).toEqual(["glm"]);
  });
});

describe("/chat with paid keys", () => {
  it("answers a text ask from Claude without touching Groq or Gemini", async () => {
    const calls = fakeFetch([["api.anthropic.com", claudeAnswer([{ type: "text", text: "Paris." }])]]);
    const response = await call("/chat", { provider: "groq", contents: [userText("capital of France?")] }, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z", GROQ_API_KEY: "g" });
    expect((await sseJSON(response)).candidates[0].content.parts[0].text).toBe("Paris.");
    expect(calls).toHaveLength(1);
    expect(calls[0].json.provider).toBeUndefined();
  });

  it("sends an ask with a picture to Claude only by default, and to GLM then Claude when PICTURE_PROVIDER_ORDER says so", async () => {
    const claudeOnly = fakeFetch([["api.anthropic.com", claudeAnswer([{ type: "text", text: "pointed" }])]]);
    const pictureBody = { contents: [{ role: "user", parts: [{ text: "where is it" }, imagePart(pngBase64(10, 10))] }] };
    const pointed = await call("/chat", pictureBody, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z" });
    expect((await sseJSON(pointed)).candidates[0].content.parts[0].text).toBe("pointed");
    expect(claudeOnly.map((recorded) => new URL(recorded.url).host)).toEqual(["api.anthropic.com"]);

    const calls = fakeFetch([
      ["api.z.ai", new Response("down", { status: 500 })],
      ["api.anthropic.com", claudeAnswer([{ type: "text", text: "clicked" }])],
    ]);
    const body = { contents: [{ role: "user", parts: [{ text: "next step" }, imagePart(pngBase64(10, 10))] }] };
    const response = await call("/chat", body, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z", PICTURE_PROVIDER_ORDER: "glm,claude" });
    expect((await sseJSON(response)).candidates[0].content.parts[0].text).toBe("clicked");
    expect(calls.map((recorded) => new URL(recorded.url).host)).toEqual(["api.z.ai", "api.anthropic.com"]);
  });

  it("sends only the newest screenshots of a long screen job", async () => {
    const calls = fakeFetch([["api.z.ai", chatAnswer({ content: "ok" })]]);
    const contents = Array.from({ length: 10 }, (_, index) => ({ role: index % 2 === 0 ? "user" : "model", parts: index % 2 === 0 ? [{ text: `step ${index}` }, imagePart(pngBase64(10, 10))] : [{ text: "done" }] }));
    await call("/chat", { contents }, { ZAI_API_KEY: "z", PICTURE_PROVIDER_ORDER: "glm" });
    const sentPictures = calls[0].bodyText.match(/data:image/g) ?? [];
    expect(sentPictures.length).toBeLessThanOrEqual(5);
  });

  it("skips a provider the request is too big for", async () => {
    const calls = fakeFetch([]);
    const response = await call("/chat", { contents: [userText("a".repeat(700_000))] }, { ANTHROPIC_API_KEY: "a" });
    expect(response.status).toBe(503);
    expect(calls).toHaveLength(0);
  });

  it("falls back to Groq when every paid provider fails", async () => {
    const calls = fakeFetch([
      ["api.anthropic.com", new Response("overloaded", { status: 529 })],
      ["api.groq.com", chatAnswer({ content: "groq backup" })],
    ]);
    const response = await call("/chat", { contents: [userText("hi")] }, { ANTHROPIC_API_KEY: "a", GROQ_API_KEY: "g" });
    expect((await sseJSON(response)).candidates[0].content.parts[0].text).toBe("groq backup");
    expect(calls[0].url).toContain("anthropic");
  });
});

describe("/gemini (helpers) with paid keys", () => {
  const generatePath = "/gemini/v1beta/models/agent-model:generateContent";

  it("answers a helper's turn from GLM first when both keys are set", async () => {
    const calls = fakeFetch([["api.z.ai", chatAnswer({ content: "made it on GLM" })]]);
    const response = await call(generatePath, { contents: [userText("build it")] }, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z" });
    expect(((await response.json()) as any).candidates[0].content.parts[0].text).toBe("made it on GLM");
    expect(calls.map((recorded) => new URL(recorded.url).host)).toEqual(["api.z.ai"]);
  });

  it("never sends a helper's turn to Claude, even when GLM is down", async () => {
    const calls = fakeFetch([
      ["api.z.ai", new Response("down", { status: 500 })],
    ]);
    await call(generatePath, { contents: [userText("build it")] }, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z" });
    expect(calls.some((recorded) => recorded.url.includes("anthropic"))).toBe(false);
  });

  it("answers a helper's turn from Claude only when HELPER_PROVIDER_ORDER says so", async () => {
    const calls = fakeFetch([["api.anthropic.com", claudeAnswer([{ type: "text", text: "made the site" }])]]);
    const response = await call(generatePath, { contents: [userText("build it")] }, { ANTHROPIC_API_KEY: "a", HELPER_PROVIDER_ORDER: "claude" });
    expect(((await response.json()) as any).candidates[0].content.parts[0].text).toBe("made the site");
    expect(calls).toHaveLength(1);
  });

  it("streams a helper's turn as one event", async () => {
    fakeFetch([["api.anthropic.com", claudeAnswer([{ type: "text", text: "streamed" }])]]);
    const response = await call("/gemini/v1beta/models/agent-model:streamGenerateContent?alt=sse", { contents: [userText("go")] }, { ANTHROPIC_API_KEY: "a", HELPER_PROVIDER_ORDER: "claude" });
    expect((await sseJSON(response)).candidates[0].content.parts[0].text).toBe("streamed");
  });

  it("goes on to NIM when GLM can't answer", async () => {
    fakeFetch([
      ["api.z.ai", new Response("down", { status: 500 })],
      ["integrate.api.nvidia.com", chatAnswer({ content: "nim" })],
    ]);
    const response = await call(generatePath, { contents: [userText("go")] }, { ZAI_API_KEY: "z", NVIDIA_API_KEY: "n" });
    expect(((await response.json()) as any).candidates[0].content.parts[0].text).toBe("nim");
  });

  it("answers 400 in Gemini's error shape when the body isn't JSON", async () => {
    const calls = fakeFetch([]);
    const response = await worker.fetch(new Request(`https://worker.test${generatePath}`, { method: "POST", body: "not json" }), makeEnv({ ZAI_API_KEY: "z" }));
    expect(response.status).toBe(400);
    expect(((await response.json()) as any).error.status).toBe("INVALID_ARGUMENT");
    expect(calls).toHaveLength(0);
  });

  it("has no /gemini-only route any more", async () => {
    const calls = fakeFetch([]);
    expect((await call("/gemini-only/v1beta/models/agent-model:generateContent", { contents: [userText("go")] }, { ANTHROPIC_API_KEY: "a" })).status).toBe(404);
    expect(calls).toHaveLength(0);
  });
});

describe("talking and requests", () => {
  const talkBody = { provider: "talk", contents: [userText("hey dottie, how are you?")], generationConfig: { maxOutputTokens: 120 } };

  it("answers talk from Groq's GPT-OSS 120B only, even with paid keys", async () => {
    const calls = fakeFetch([["api.groq.com", chatAnswer({ content: "Doing great!" })]]);
    const response = await call("/chat", talkBody, { GROQ_API_KEY: "g", ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z" });
    expect((await sseJSON(response)).candidates[0].content.parts[0].text).toBe("Doing great!");
    expect(calls).toHaveLength(1);
    expect(calls[0].json.model).toBe("openai/gpt-oss-120b");
    expect(calls[0].json.reasoning_effort).toBe("low");
  });

  it("falls back from GPT-OSS 120B to 20B when the 120B is busy", async () => {
    // fakeFetch keeps answering with the first matching rule, so the answer depends on the model asked.
    const calls = fakeFetch([
      ["api.groq.com", (recorded) => (recorded.json as { model: string }).model === "openai/gpt-oss-120b"
        ? new Response("busy", { status: 503 })
        : chatAnswer({ content: "hi" })],
    ]);
    const response = await call("/chat", talkBody, { GROQ_API_KEY: "g" });
    expect(response.status).toBe(200);
    expect((await sseJSON(response)).candidates[0].content.parts[0].text).toBe("hi");
    expect(calls.map((recorded) => recorded.json.model)).toEqual(["openai/gpt-oss-120b", "openai/gpt-oss-20b"]);
  });

  it("gives Groq its one hand_to_claude control and hands the call back as a function call", async () => {
    const handOver = { id: "h1", type: "function", function: { name: "hand_to_claude", arguments: '{"needs_screen":true}' } };
    const calls = fakeFetch([["api.groq.com", chatAnswer({ role: "assistant", content: null, tool_calls: [handOver] })]]);
    const body = {
      ...talkBody,
      contents: [userText("move my tasks to monday")],
      tools: [{ functionDeclarations: [{ name: "hand_to_claude", description: "Give this ask to Claude.", parameters: { type: "OBJECT", properties: { needs_screen: { type: "BOOLEAN" } }, required: ["needs_screen"] } }] }],
    };
    const response = await call("/chat", body, { GROQ_API_KEY: "g", ANTHROPIC_API_KEY: "a" });
    const parts = (await sseJSON(response)).candidates[0].content.parts;
    expect(parts.some((part: { functionCall?: { name: string; args: { needs_screen: boolean } } }) =>
      part.functionCall?.name === "hand_to_claude" && part.functionCall.args.needs_screen === true)).toBe(true);
    expect(calls).toHaveLength(1);
    expect(new URL(calls[0].url).host).toBe("api.groq.com");
    expect(calls[0].json.tools[0].function.name).toBe("hand_to_claude");
  });

  it("adds built-in tools after the request's own and keeps a bigger answer budget", () => {
    const extras = { reasoning_effort: "low" };
    expect(withBuiltInTools(extras, { max_tokens: 160 }, [])).toBe(extras);
    expect(withBuiltInTools(extras, { tools: [{ type: "function" }], max_tokens: 160 }, [{ type: "browser_search" }]))
      .toEqual({ reasoning_effort: "low", tools: [{ type: "function" }, { type: "browser_search" }], max_tokens: 1024 });
    expect(withBuiltInTools({}, { max_tokens: 4000 }, [{ type: "browser_search" }]).max_tokens).toBe(4000);
    expect(withBuiltInTools({}, {}, [{ type: "browser_search" }]).max_tokens).toBe(1024);
    expect(groqBrowserSearchTools("openai/gpt-oss-20b")).toEqual([{ type: "browser_search" }]);
    expect(groqBrowserSearchTools("qwen/qwen3.8-27b")).toEqual([]);
  });

  it("gives the talker Groq's own browser search beside hand_to_claude, with room for the search", async () => {
    const calls = fakeFetch([["api.groq.com", chatAnswer({ content: "it's 31 degrees and sunny in dhaka【0†weather.com】" })]]);
    const body = {
      ...talkBody,
      contents: [userText("what's the weather in dhaka")],
      tools: [{ functionDeclarations: [{ name: "hand_to_claude", description: "Give this ask to Claude.", parameters: { type: "OBJECT", properties: {} } }] }],
      generationConfig: { maxOutputTokens: 160 },
    };
    const response = await call("/chat", body, { GROQ_API_KEY: "g" });
    const parts = (await sseJSON(response)).candidates[0].content.parts;
    expect(parts[0].text).toBe("it's 31 degrees and sunny in dhaka");
    expect(calls[0].json.tools.map((tool: { type: string; function?: { name: string } }) => tool.function?.name ?? tool.type))
      .toEqual(["hand_to_claude", "browser_search"]);
    expect(calls[0].json.max_tokens).toBe(1024);
    expect(calls[0].json.reasoning_effort).toBe("low");
  });

  it("gives browser search even when the talker sends no tools of its own", async () => {
    const calls = fakeFetch([["api.groq.com", chatAnswer({ content: "hi" })]]);
    await call("/chat", talkBody, { GROQ_API_KEY: "g" });
    expect(calls[0].json.tools).toEqual([{ type: "browser_search" }]);
  });

  it("asks again without browser search when Groq turns it down", async () => {
    const calls = fakeFetch([
      ["api.groq.com", (recorded) => Array.isArray((recorded.json as { tools?: unknown[] }).tools)
        ? new Response(JSON.stringify({ error: { message: "browser_search not supported" } }), { status: 400 })
        : chatAnswer({ content: "hey there" })],
    ]);
    const response = await call("/chat", talkBody, { GROQ_API_KEY: "g" });
    expect((await sseJSON(response)).candidates[0].content.parts[0].text).toBe("hey there");
    expect(calls).toHaveLength(2);
    expect(calls[1].json.tools).toBeUndefined();
    expect(calls[1].json.model).toBe("openai/gpt-oss-120b");
  });

  it("leaves browser search off with GROQ_TALK_WEB_SEARCH=off and for models that aren't GPT-OSS", async () => {
    let calls = fakeFetch([["api.groq.com", chatAnswer({ content: "hi" })]]);
    await call("/chat", talkBody, { GROQ_API_KEY: "g", GROQ_TALK_WEB_SEARCH: " OFF " });
    expect(calls[0].json.tools).toBeUndefined();
    expect(calls[0].json.max_tokens).toBe(120);
    calls = fakeFetch([["api.groq.com", chatAnswer({ content: "hi" })]]);
    await call("/chat", talkBody, { GROQ_API_KEY: "g", GROQ_TALK_MODELS: "qwen/qwen3.8-27b" });
    expect(calls[0].json.tools).toBeUndefined();
  });

  it("never gives browser search to Groq outside the talker", async () => {
    const calls = fakeFetch([["api.groq.com", chatAnswer({ content: "a quick answer" })]]);
    await call("/chat", { provider: "groq", contents: [userText("summarize this")] }, { GROQ_API_KEY: "g" });
    expect(calls).toHaveLength(1);
    expect(calls[0].json.tools).toBeUndefined();
  });

  it("follows GROQ_TALK_MODELS, trying the next when one fails", async () => {
    const calls = fakeFetch([
      ["api.groq.com", new Response("busy", { status: 503 })],
      ["api.groq.com", chatAnswer({ content: "hi" })],
    ]);
    await call("/chat", talkBody, { GROQ_API_KEY: "g", GROQ_TALK_MODELS: "small-a,small-b" });
    expect(calls.map((recorded) => recorded.json.model)).toEqual(["small-a", "small-b"]);
  });

  it("says so when talking can't happen", async () => {
    expect((await call("/chat", talkBody, {})).status).toBe(503);
    fakeFetch([["api.groq.com", new Response("down", { status: 500 })], ["api.groq.com", new Response("down", { status: 500 })]]);
    expect((await call("/chat", talkBody, { GROQ_API_KEY: "g" })).status).toBe(503);
    const tooBig = await call("/chat", { provider: "talk", contents: [userText("a".repeat(200_000))] }, { GROQ_API_KEY: "g" });
    expect(tooBig.status).toBe(413);
  });

  it("keeps the words Groq wrote when it calls a plain answer a broken tool call", async () => {
    const toolUseFailed = JSON.stringify({ error: { code: "tool_use_failed", failed_generation: "REQUEST SCREEN" } });
    const calls = fakeFetch([["api.groq.com", new Response(toolUseFailed, { status: 400 })]]);
    const response = await call("/chat", talkBody, { GROQ_API_KEY: "g" });
    console.log("DEBUG", response.status, await response.clone().text(), JSON.stringify(calls.map((c) => c.json.model)));
    expect(response.status).toBe(200);
    expect((await sseJSON(response)).candidates[0].content.parts[0].text).toBe("REQUEST SCREEN");
    expect(calls).toHaveLength(1);
  });

  it("answers 503 at once and says why when the request route has no key", async () => {
    const warnings = vi.spyOn(console, "warn").mockImplementation(() => {});
    const calls = fakeFetch([]);
    const response = await call("/chat", { provider: "request", contents: [userText("can you see my screen")] }, { GROQ_API_KEY: "g", ZAI_API_KEY: "z" });
    expect(response.status).toBe(503);
    expect(calls).toHaveLength(0);
    expect(warnings.mock.calls.some((args) => String(args[0]).includes("ANTHROPIC_API_KEY"))).toBe(true);
    warnings.mockRestore();
  });

  it("sends a handed-over request to Claude only, with a picture, never GLM", async () => {
    const calls = fakeFetch([["api.anthropic.com", claudeAnswer([{ type: "text", text: "On it." }])]]);
    const body = { provider: "request", contents: [{ role: "user", parts: [{ text: "what's this error?" }, imagePart(pngBase64(10, 10))] }] };
    const response = await call("/chat", body, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z", GROQ_API_KEY: "g" });
    expect((await sseJSON(response)).candidates[0].content.parts[0].text).toBe("On it.");
    expect(calls.map((recorded) => new URL(recorded.url).host)).toEqual(["api.anthropic.com"]);
  });

  it("caches a request's conversation only when the app asks for it", async () => {
    const calls = fakeFetch([["api.anthropic.com", claudeAnswer([{ type: "text", text: "You're Wasee." }])]]);
    const contents = [userText("I'm Wasee"), { role: "model", parts: [{ text: "Hi Wasee!" }] }, userText("what's my name?")];
    await call("/chat", { provider: "request", cacheConversation: true, contents }, { ANTHROPIC_API_KEY: "a" });
    await call("/chat", { provider: "request", contents }, { ANTHROPIC_API_KEY: "a" });
    const [cachedCall, plainCall] = calls.map((recorded) => recorded.json as { messages: Array<{ content: Array<Record<string, unknown>> }> });
    expect(cachedCall.messages[1].content[0].cache_control).toEqual({ type: "ephemeral" });
    expect(JSON.stringify(plainCall.messages)).not.toContain("cache_control");
    expect(JSON.stringify(cachedCall)).not.toContain("cacheConversation");
  });

  it("answers 503 for a request when Claude can't, and follows REQUEST_PROVIDER_ORDER", async () => {
    const calls = fakeFetch([["api.anthropic.com", new Response("overloaded", { status: 529 })]]);
    const failed = await call("/chat", { provider: "request", contents: [userText("do it")] }, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z" });
    expect(failed.status).toBe(503);
    expect(calls.every((recorded) => recorded.url.includes("anthropic"))).toBe(true);
    const glmCalls = fakeFetch([["api.z.ai", chatAnswer({ content: "glm" })]]);
    await call("/chat", { provider: "request", contents: [userText("do it")] }, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z", REQUEST_PROVIDER_ORDER: "glm" });
    expect(glmCalls).toHaveLength(1);
  });

  it("asks only Claude for a screen job's plan by default, and follows PLAN_PROVIDER_ORDER", async () => {
    const claudeByDefault = fakeFetch([["api.anthropic.com", claudeAnswer([{ type: "text", text: "{\"can_guess\":false}" }])]]);
    const planned = await call("/chat", { provider: "plan", contents: [userText("open numbers")] }, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z", GROQ_API_KEY: "g" });
    expect((await sseJSON(planned)).candidates[0].content.parts[0].text).toContain("can_guess");
    expect(claudeByDefault.map((recorded) => new URL(recorded.url).host)).toEqual(["api.anthropic.com"]);

    const glmFirst = fakeFetch([["api.z.ai", chatAnswer({ content: "{\"can_guess\":false}" })]]);
    await call("/chat", { provider: "plan", contents: [userText("open numbers")] }, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z", PLAN_PROVIDER_ORDER: "glm,claude" });
    expect(glmFirst.map((recorded) => new URL(recorded.url).host)).toEqual(["api.z.ai"]);

    const glmDown = fakeFetch([
      ["api.z.ai", new Response("busy", { status: 400 })],
      ["api.anthropic.com", claudeAnswer([{ type: "text", text: "{}" }])],
    ]);
    const fellBack = await call("/chat", { provider: "plan", contents: [userText("open numbers")] }, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z", PLAN_PROVIDER_ORDER: "glm,claude" });
    expect(fellBack.status).toBe(200);
    expect(glmDown.some((recorded) => recorded.url.includes("anthropic"))).toBe(true);

    const claudeOnly = fakeFetch([["api.anthropic.com", claudeAnswer([{ type: "text", text: "{}" }])]]);
    await call("/chat", { provider: "plan", contents: [userText("open numbers")] }, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z", PLAN_PROVIDER_ORDER: "claude" });
    expect(claudeOnly.map((recorded) => new URL(recorded.url).host)).toEqual(["api.anthropic.com"]);
  });

  it("asks only Claude for Jev's advisor, and follows ADVISOR_PROVIDER_ORDER", async () => {
    const claudeOnly = fakeFetch([["api.anthropic.com", claudeAnswer([{ type: "text", text: "{\"do\":\"none\"}" }])]]);
    const advised = await call("/chat", { provider: "advisor", contents: [userText("which email is newest?")] }, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z" });
    expect((await sseJSON(advised)).candidates[0].content.parts[0].text).toContain("none");
    expect(claudeOnly.map((recorded) => new URL(recorded.url).host)).toEqual(["api.anthropic.com"]);

    const claudeDown = fakeFetch([
      ["api.anthropic.com", new Response("busy", { status: 529 })],
      ["api.z.ai", chatAnswer({ content: "glm" })],
    ]);
    const failed = await call("/chat", { provider: "advisor", contents: [userText("which email?")] }, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z" });
    expect(failed.ok).toBe(false);
    expect(claudeDown.some((recorded) => recorded.url.includes("api.z.ai"))).toBe(false);

    const glmChosen = fakeFetch([["api.z.ai", chatAnswer({ content: "glm" })]]);
    await call("/chat", { provider: "advisor", contents: [userText("which email?")] }, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z", ADVISOR_PROVIDER_ORDER: "glm" });
    expect(glmChosen.map((recorded) => new URL(recorded.url).host)).toEqual(["api.z.ai"]);
  });

  it("asks the stronger model for a stuck job's boss, without turning thinking off", async () => {
    const calls = fakeFetch([["api.anthropic.com", claudeAnswer([{ type: "text", text: "{\"do\":\"done\"}" }])]]);
    const answered = await call("/chat", { provider: "boss", contents: [userText("what now?")] }, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z" });
    expect((await sseJSON(answered)).candidates[0].content.parts[0].text).toContain("done");
    expect(calls.length).toBe(1);
    const sent = calls[0].json as any;
    expect(sent.model).toBe("claude-sonnet-5-6");
    expect(sent.thinking).toBeUndefined();
    expect(sent.output_config).toEqual({ effort: "low" });
  });

  it("follows BOSS_MODELS, and leaves the advisor on Haiku with thinking off", async () => {
    const chosen = fakeFetch([["api.anthropic.com", claudeAnswer([{ type: "text", text: "{}" }])]]);
    const env = { ANTHROPIC_API_KEY: "a", BOSS_MODELS: "claude-opus-5-6" };
    await call("/chat", { provider: "boss", contents: [userText("what now?")] }, env);
    expect((chosen[0].json as any).model).toBe("claude-opus-5-6");

    const advisor = fakeFetch([["api.anthropic.com", claudeAnswer([{ type: "text", text: "{}" }])]]);
    await call("/chat", { provider: "advisor", contents: [userText("which?")] }, env);
    expect(advisor[0].json as any).toMatchObject({ model: "claude-haiku-5-5", thinking: { type: "disabled" } });
    expect((advisor[0].json as any).output_config).toBeUndefined();
  });

  it("lets Haiku answer when the stronger model can't, and never another company's model", async () => {
    const sonnetBusy = fakeFetch([
      ["api.anthropic.com", (asked) => (asked.json as any).model === "claude-sonnet-5-6" ? new Response("busy", { status: 529 }) : claudeAnswer([{ type: "text", text: "from haiku" }])],
    ]);
    const answered = await call("/chat", { provider: "boss", contents: [userText("what now?")] }, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z" });
    expect((await sseJSON(answered)).candidates[0].content.parts[0].text).toBe("from haiku");
    expect(sonnetBusy.map((asked) => (asked.json as any).model)).toEqual(["claude-sonnet-5-6", "claude-haiku-5-5"]);

    const allBusy = fakeFetch([["api.anthropic.com", new Response("busy", { status: 529 })], ["api.z.ai", chatAnswer({ content: "glm" })]]);
    const failed = await call("/chat", { provider: "boss", contents: [userText("what now?")] }, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z", GROQ_API_KEY: "g" });
    expect(failed.status).toBe(503);
    expect(new Set(allBusy.map((asked) => new URL(asked.url).host))).toEqual(new Set(["api.anthropic.com"]));
  });

  it("uses low effort for every Claude model that refuses thinking off", () => {
    const { extrasForModel } = anthropicProvider("a");
    for (const model of ["claude-sonnet-5-5", "claude-sonnet-5-6", "claude-opus-5-5", "claude-opus-5-6"]) {
      expect(extrasForModel(model)).toEqual({ output_config: { effort: "low" } });
    }
    for (const model of ["claude-haiku-5-5", "claude-opus-5"]) expect(extrasForModel(model)).toEqual({ thinking: { type: "disabled" } });
  });

  it("keeps Claude first for other text asks", async () => {
    const calls = fakeFetch([["api.anthropic.com", claudeAnswer([{ type: "text", text: "hi" }])]]);
    await call("/chat", { provider: "groq", contents: [userText("write a note")] }, { ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z" });
    expect(new URL(calls[0].url).host).toBe("api.anthropic.com");
  });
});

describe("GET /config", () => {
  it("shows Claude and GLM as off or with their models", async () => {
    const off = (await (await worker.fetch(new Request("https://worker.test/config"), makeEnv())).json()) as any;
    expect(off).toMatchObject({ claude: "off", glm: "off" });
    const on = (await (await worker.fetch(new Request("https://worker.test/config"), makeEnv({ ANTHROPIC_API_KEY: "a", ZAI_API_KEY: "z", ZAI_MODELS: "g" }))).json()) as any;
    expect(on).toMatchObject({ claude: "default", glm: "g" });
  });
});
