import React, { useEffect, useState, useRef } from "react";
import ResearchFeed from "./components/ResearchFeed";
import TokenTracker from "./components/TokenTracker";
import EventLogPanel from "./components/EventLogPanel";
import { AudioContextManager } from "./audio/AudioContextManager";

function App() {
  const [isSpeaking, setIsSpeaking] = useState(false);
  const [showLog, setShowLog] = useState(false);
  const [isSessionActive, setIsSessionActive] = useState(false);
  const [modalUrl, setModalUrl] = useState<string | null>(null);
  const [modalTitle, setModalTitle] = useState<string>("");
  const audioManager = useRef<AudioContextManager | null>(null);

  useEffect(() => {
    audioManager.current = new AudioContextManager();

    // @ts-ignore
    const removeSpeakingListener = window.electronAPI?.onAgentSpeaking(
      (speaking) => {
        console.log("[UI] Agent speaking:", speaking);
        setIsSpeaking(speaking);
        if (speaking) {
          // Reset speaking state after a short delay
          setTimeout(() => setIsSpeaking(false), 3000);
        } else {
          // If agent stops speaking (e.g. interrupted), stop playback
          audioManager.current?.stopPlayback();
        }
      }
    );

    // @ts-ignore
    const removeModelListener = window.electronAPI?.onModelEvent((event) => {
      console.log("[UI] Model Event:", event);
      if (event.type === "interruption") {
        audioManager.current?.stopPlayback();
        setIsSpeaking(false);
      }
    });

    // @ts-ignore
    const removeOpenUrlListener = window.electronAPI?.onOpenUrl((data) => {
      console.log("[UI] Open URL:", data);
      setModalUrl(data.url);
      setModalTitle(data.title || "Research Link");
    });

    return () => {
      audioManager.current?.stop();
      if (typeof removeSpeakingListener === "function")
        removeSpeakingListener();
      if (typeof removeModelListener === "function") removeModelListener();
      if (typeof removeOpenUrlListener === "function") removeOpenUrlListener();
    };
  }, []);

  const handleToggleSession = async () => {
    if (isSessionActive) {
      // @ts-ignore
      window.electronAPI?.stopSession();
      audioManager.current?.stop();
      setIsSessionActive(false);
    } else {
      // @ts-ignore
      window.electronAPI?.startSession();
      await audioManager.current?.start();
      setIsSessionActive(true);
    }
  };

  return (
    <div
      style={{
        fontFamily: "'Outfit', sans-serif",
        backgroundColor: "var(--bg-deep-space)",
        color: "var(--text-main)",
        height: "100vh",
        display: "flex",
        flexDirection: "column",
        overflow: "hidden",
      }}
    >
      <header
        style={{
          display: "flex",
          justifyContent: "space-between",
          alignItems: "center",
          padding: "24px 40px",
          background:
            "linear-gradient(180deg, rgba(36, 40, 59, 0.5) 0%, rgba(36, 40, 59, 0) 100%)",
          borderBottom: "1px solid rgba(65, 157, 255, 0.1)",
          zIndex: 10,
        }}
      >
        <div style={{ display: "flex", alignItems: "center", gap: "24px" }}>
          <div style={{ display: "flex", flexDirection: "column" }}>
            <h1
              style={{
                margin: 0,
                fontSize: "1.8rem",
                fontWeight: 700,
                letterSpacing: "-0.02em",
                color: "var(--color-desert-sand)",
                textTransform: "uppercase",
                paddingBottom: "4px",
              }}
            >
              Of Sand and Stars
            </h1>
            <span
              style={{
                fontSize: "1rem",
                color: "var(--color-starry-blue)",
                opacity: 0.8,
                fontWeight: 600,
              }}
            >
              AI AGENT CO-HOST
            </span>
          </div>

          <div
            style={{
              display: "flex",
              alignItems: "center",
              gap: "12px",
              marginLeft: "20px",
            }}
          >
            <button
              onClick={handleToggleSession}
              style={{
                backgroundColor: isSessionActive
                  ? "rgba(244, 67, 54, 0.1)"
                  : "rgba(65, 157, 255, 0.1)",
                color: isSessionActive ? "#FF5252" : "var(--color-starry-blue)",
                border: `1px solid ${
                  isSessionActive ? "#FF5252" : "var(--color-starry-blue)"
                }`,
                padding: "10px 20px",
                borderRadius: "12px",
                cursor: "pointer",
                fontSize: "0.9rem",
                fontWeight: 600,
                transition: "all 0.2s ease",
                display: "flex",
                alignItems: "center",
                gap: "8px",
              }}
            >
              <div
                style={{
                  width: "8px",
                  height: "8px",
                  borderRadius: "50%",
                  backgroundColor: isSessionActive
                    ? "#FF5252"
                    : "var(--color-starry-blue)",
                  boxShadow: isSessionActive
                    ? "0 0 10px #FF5252"
                    : "0 0 10px var(--color-starry-blue)",
                  animation: isSessionActive ? "pulse 2s infinite" : "none",
                }}
              />
              {isSessionActive ? "DISCONNECT" : "START NEW SESSION"}
            </button>

            {!isSessionActive && (
              <button
                onClick={() => {
                  console.log("[UI] Resume Session clicked");
                  // @ts-ignore
                  window.electronAPI?.resumeSession();
                  audioManager.current?.start();
                  setIsSessionActive(true);
                }}
                style={{
                  backgroundColor: "rgba(224, 201, 166, 0.1)",
                  color: "var(--color-desert-sand)",
                  border: "1px solid var(--color-desert-sand)",
                  padding: "10px 20px",
                  borderRadius: "12px",
                  cursor: "pointer",
                  fontSize: "0.9rem",
                  fontWeight: 600,
                  transition: "all 0.2s ease",
                  display: "flex",
                  alignItems: "center",
                  gap: "8px",
                }}
              >
                RESUME SESSION
              </button>
            )}

            <button
              onClick={() => setShowLog(!showLog)}
              style={{
                backgroundColor: "transparent",
                color: "var(--text-main)",
                border: "1px solid rgba(169, 177, 214, 0.2)",
                padding: "10px 16px",
                borderRadius: "12px",
                cursor: "pointer",
                fontSize: "0.9rem",
                fontWeight: 500,
                transition: "all 0.2s ease",
              }}
            >
              {showLog ? "HIDE LOG" : "SHOW LOG"}
            </button>
          </div>
        </div>

        <div style={{ display: "flex", alignItems: "center", gap: "32px" }}>
          {isSpeaking && (
            <div
              style={{
                display: "flex",
                alignItems: "center",
                gap: "8px",
                color: "var(--color-starry-blue)",
                fontWeight: 600,
                fontSize: "0.9rem",
                letterSpacing: "0.05em",
              }}
            >
              <div className="speaking-indicator" />
              AGENT SPEAKING
            </div>
          )}
          <TokenTracker />
        </div>
      </header>

      <div
        style={{
          flex: 1,
          display: "flex",
          flexDirection: "row",
          overflow: "hidden",
        }}
      >
        <main
          style={{
            flex: 1,
            padding: "40px",
            overflowY: "auto",
            position: "relative",
          }}
        >
          <div style={{ maxWidth: "1200px", margin: "0 auto" }}>
            <ResearchFeed
              onOpenUrl={(url: string, title?: string) => {
                setModalUrl(url);
                setModalTitle(title || "Research Link");
              }}
            />
          </div>
        </main>
        {showLog && <EventLogPanel />}
      </div>

      {modalUrl && (
        <div
          style={{
            position: "fixed",
            top: 0,
            left: 0,
            right: 0,
            bottom: 0,
            backgroundColor: "rgba(0, 0, 0, 0.8)",
            display: "flex",
            justifyContent: "center",
            alignItems: "center",
            zIndex: 1000,
            backdropFilter: "blur(4px)",
          }}
          onClick={() => setModalUrl(null)}
        >
          <div
            style={{
              width: "90%",
              height: "90%",
              backgroundColor: "#1A1B26",
              borderRadius: "20px",
              display: "flex",
              flexDirection: "column",
              overflow: "hidden",
              border: "1px solid rgba(224, 201, 166, 0.2)",
              boxShadow: "0 20px 50px rgba(0, 0, 0, 0.5)",
            }}
            onClick={(e) => e.stopPropagation()}
          >
            <div
              style={{
                padding: "16px 24px",
                display: "flex",
                justifyContent: "space-between",
                alignItems: "center",
                borderBottom: "1px solid rgba(224, 201, 166, 0.1)",
              }}
            >
              <h3 style={{ margin: 0, color: "var(--color-desert-sand)" }}>
                {modalTitle}
              </h3>
              <button
                onClick={() => setModalUrl(null)}
                style={{
                  backgroundColor: "transparent",
                  border: "none",
                  color: "#A9B1D6",
                  fontSize: "1.5rem",
                  cursor: "pointer",
                }}
              >
                ×
              </button>
            </div>
            <iframe
              src={modalUrl}
              style={{
                flex: 1,
                border: "none",
                backgroundColor: "white",
              }}
              title={modalTitle}
            />
          </div>
        </div>
      )}

      <style>{`
        @keyframes pulse {
          0% { transform: scale(1); opacity: 1; }
          50% { transform: scale(1.5); opacity: 0.5; }
          100% { transform: scale(1); opacity: 1; }
        }
        .speaking-indicator {
          width: 12px;
          height: 12px;
          background-color: var(--color-starry-blue);
          border-radius: 50%;
          box-shadow: 0 0 15px var(--color-starry-blue);
          animation: pulse 1.5s infinite ease-in-out;
        }
        ::-webkit-scrollbar {
          width: 8px;
        }
        ::-webkit-scrollbar-track {
          background: transparent;
        }
        ::-webkit-scrollbar-thumb {
          background: rgba(169, 177, 214, 0.1);
          border-radius: 10px;
        }
        ::-webkit-scrollbar-thumb:hover {
          background: rgba(169, 177, 214, 0.2);
        }
      `}</style>
    </div>
  );
}

export default App;
