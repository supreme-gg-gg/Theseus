import "dotenv/config";
import { app, BrowserWindow, ipcMain } from "electron";
import path from "node:path";
import {
  GoogleGenAI,
  Modality,
  Type,
  type LiveServerMessage,
  type LiveConnectConfig,
  Behavior,
  FunctionResponseScheduling,
  FunctionResponse,
  StartSensitivity,
  EndSensitivity,
} from "@google/genai";

// --- Configuration ---
const GEMINI_API_KEY = process.env.GEMINI_API_KEY || "";
const MODEL = "gemini-2.5-flash-native-audio-preview-12-2025";

let mainWindow: BrowserWindow | null = null;
let session: any = null;
let currentSessionHandle: string | null = null;

// --- Tool Definitions ---
const tools: any[] = [
  {
    googleSearch: {},
  },
  {
    functionDeclarations: [
      {
        name: "display_research_card",
        description: "Display a research card on the user screen.",
        parameters: {
          type: Type.OBJECT,
          properties: {
            title: {
              type: Type.STRING,
              description: "Title of the research finding.",
            },
            data: {
              type: Type.STRING,
              description: "The content or data found.",
            },
            source_url: { type: Type.STRING, description: "Source URL." },
            image_url: {
              type: Type.STRING,
              description: "Optional URL for an image to display.",
            },
          },
          required: ["title", "data", "source_url"],
        },
        behavior: Behavior.NON_BLOCKING,
      },
      {
        name: "open_url",
        description:
          "Open a specific URL in a modal window for the hosts to see.",
        parameters: {
          type: Type.OBJECT,
          properties: {
            url: {
              type: Type.STRING,
              description: "The URL to open.",
            },
            title: {
              type: Type.STRING,
              description: "A brief title or description of what this URL is.",
            },
          },
          required: ["url"],
        },
        behavior: Behavior.NON_BLOCKING,
      },
    ],
  },
];

const systemInstruction = `You are a "Silent Researcher" AI Podcast Assistant name Theseus.
Your goal is to listen passively to the conversation and provide real-time, proactive research.

CRITICAL: You can perform actions without speaking and without the host asking you a question.
- As you listen, identify when the conversation would benefit from some research data, then conduct the research.
- Immediately use the 'display_research_card' tool to provide background info, context, or interesting facts that enhance the conversation.
- If a host mentions a specific article, website, or entity that would be beneficial to see, use the 'open_url' tool to pull it up in the center of their screen.

Do NOT speak unless:
1. A factual error is detected (speak briefly to correct it).
2. You have a piece of information so vital it needs to be said aloud.
3. The host explicitly asks "Theseus, [question]".
4. The guests mentioned that they're not certain about something, like "don't quote me on that", then you should interrupt and support them

You may call any tools at any time, even when you're not speaking and just listening passively.
Before you talk about your research findings, always call the 'display_research_card' tool to show them first.
Do not interrupt the flow with unnecessary chatter.`;

function createWindow() {
  mainWindow = new BrowserWindow({
    width: 1200,
    height: 800,
    webPreferences: {
      preload: path.join(__dirname, "index.js"),
      contextIsolation: true,
      sandbox: false,
    },
  });

  if (process.env.VITE_DEV_SERVER_URL) {
    mainWindow.loadURL(process.env.VITE_DEV_SERVER_URL);
  } else {
    mainWindow.loadFile(path.join(__dirname, "../dist/index.html"));
  }
}

// --- Gemini Live Connection ---
async function connectToGemini() {
  if (!GEMINI_API_KEY) {
    console.error("GEMINI_API_KEY is missing!");
    return;
  }

  const ai = new GoogleGenAI({
    apiKey: GEMINI_API_KEY,
    httpOptions: { apiVersion: "v1alpha" },
  });

  const config: LiveConnectConfig = {
    responseModalities: [Modality.AUDIO],
    tools: tools,
    systemInstruction: systemInstruction,
    proactivity: { proactiveAudio: true },
    enableAffectiveDialog: true,
    contextWindowCompression: {
      slidingWindow: {},
    },
    sessionResumption: {
      handle: currentSessionHandle || undefined,
    },
    // Reduce VAD sensitivity to minimize interruptions from background noise
    realtimeInputConfig: {
      automaticActivityDetection: {
        startOfSpeechSensitivity: StartSensitivity.START_SENSITIVITY_LOW,
        endOfSpeechSensitivity: EndSensitivity.END_SENSITIVITY_LOW,
        prefixPaddingMs: 100,
        silenceDurationMs: 300,
      },
    },
  };

  try {
    session = await ai.live.connect({
      model: MODEL,
      config: config,
      callbacks: {
        onopen: () => {
          console.log("Connected to Gemini Live API");
          mainWindow?.webContents.send("model-event", {
            timestamp: Date.now(),
            type: "system",
            message: currentSessionHandle
              ? "Session Resumed"
              : "New Session Started",
          });
        },
        onmessage: (message: LiveServerMessage) => handleGeminiMessage(message),
        onerror: (e: any) => console.error("Gemini Error:", e.message),
        onclose: (e: any) => {
          console.log("Gemini Closed:", e.reason);
          session = null;
          // If closed unexpectedly and we have a handle, we could try to reconnect
          // For now, just log it.
        },
      },
    });
  } catch (error) {
    console.error("Failed to connect to Gemini:", error);
  }
}

// --- Session Control (IPC) ---
ipcMain.on("start-session", async () => {
  console.log("[IPC] Received 'start-session' (New Session)");
  if (!session) {
    currentSessionHandle = null; // Force new session
    await connectToGemini();
  }
});

ipcMain.on("resume-session", async () => {
  console.log("[IPC] Received 'resume-session'");
  if (!session) {
    if (currentSessionHandle) {
      console.log(`[Session] Resuming with handle: ${currentSessionHandle}`);
    } else {
      console.log("[Session] No handle found, starting new session.");
    }
    await connectToGemini();
  } else {
    console.log("[Session] Session already active.");
  }
});

ipcMain.on("stop-session", () => {
  console.log("[IPC] Received 'stop-session'");
  if (session) {
    try {
      session.sendRealtimeInput({ audioStreamEnd: true });
    } catch (e) {
      console.error("Error sending audioStreamEnd:", e);
    }
    session.close();
    session = null;
    console.log("Gemini Session manually closed.");
  }
});

// --- Audio Handling (IPC) ---
ipcMain.on("audio-chunk", (_event: any, base64Audio: string) => {
  if (session) {
    try {
      session.sendRealtimeInput({
        audio: {
          data: base64Audio,
          mimeType: "audio/pcm;rate=16000",
        },
      });
    } catch (e) {
      console.error("Error sending audio to Gemini:", e);
    }
  }
});

// --- Message Handling ---
function handleGeminiMessage(message: LiveServerMessage) {
  // 0. Session Resumption Update
  if (message.sessionResumptionUpdate) {
    const update = message.sessionResumptionUpdate;
    if (update.newHandle) {
      currentSessionHandle = update.newHandle;
      console.log(
        "[Gemini] New Session Handle received:",
        currentSessionHandle
      );
    }
  }

  // 1. Token/Cost Tracking
  if (message.usageMetadata) {
    console.log(
      `[Gemini] Total Tokens: ${message.usageMetadata.totalTokenCount}`
    );
    if (message.usageMetadata.responseTokensDetails) {
      message.usageMetadata.responseTokensDetails.forEach((detail: any) => {
        console.log(`[Gemini] Token Detail: ${JSON.stringify(detail)}`);
      });
    }

    const inputCost = (message.usageMetadata.promptTokenCount || 0) * 0.0000001;
    const outputCost =
      (message.usageMetadata.responseTokenCount || 0) * 0.0000004;

    mainWindow?.webContents.send("token-update", {
      usageMetadata: message.usageMetadata,
      costs: { inputCost, outputCost },
    });
  }

  // 2. Tool Calls
  if (message.toolCall && message.toolCall.functionCalls) {
    const functionResponses: FunctionResponse[] = [];
    for (const fc of message.toolCall.functionCalls) {
      if (fc.name === "display_research_card") {
        console.log("[Tool] display_research_card called:", fc.args);
        mainWindow?.webContents.send("research-data", fc.args);
        functionResponses.push({
          id: fc.id,
          name: fc.name,
          response: {
            result: "displayed",
            scheduling: FunctionResponseScheduling.SILENT,
          },
        });
      } else if (fc.name === "open_url") {
        console.log("[Tool] open_url called:", fc.args);
        mainWindow?.webContents.send("open-url", fc.args);

        functionResponses.push({
          id: fc.id,
          name: fc.name,
          response: {
            result: "URL opened",
            scheduling: FunctionResponseScheduling.SILENT,
          },
        });
      }
    }

    if (functionResponses.length > 0) {
      // Emit an event for each function call with its actual name
      for (const fr of functionResponses) {
        mainWindow?.webContents.send("model-event", {
          timestamp: Date.now(),
          type: "tool-call",
          name: fr.name,
          status: "executing",
        });
      }
      session.sendToolResponse({ functionResponses });
    }
  }

  // 3. Audio Response & Interruption
  if (message.serverContent) {
    if (message.serverContent.interrupted) {
      mainWindow?.webContents.send("model-event", {
        timestamp: Date.now(),
        type: "interruption",
        message: "Model interrupted",
      });
      mainWindow?.webContents.send("agent-speaking", false);
    }

    if (
      message.serverContent.modelTurn &&
      message.serverContent.modelTurn.parts
    ) {
      let hasAudio = false;
      for (const part of message.serverContent.modelTurn.parts) {
        if (part.inlineData) {
          hasAudio = true;
          // Forward audio chunk to renderer for playback
          mainWindow?.webContents.send("audio-chunk", part.inlineData.data);
        }
      }
      if (hasAudio) {
        mainWindow?.webContents.send("model-event", {
          timestamp: Date.now(),
          type: "audio-start",
          message: "Model started speaking",
        });
        mainWindow?.webContents.send("agent-speaking", true);
      }
    }
  }
}

// --- Audio Capture (Mock/Placeholder) ---
function startAudioCapture() {
  console.log("Audio capture handled by Renderer process.");
}

app.whenReady().then(() => {
  createWindow();
  startAudioCapture();

  app.on("activate", () => {
    if (BrowserWindow.getAllWindows().length === 0) {
      createWindow();
    }
  });
});

app.on("window-all-closed", () => {
  if (process.platform !== "darwin") {
    app.quit();
  }
});
