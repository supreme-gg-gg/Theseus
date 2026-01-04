import React, { useEffect, useState, useRef } from "react";

interface ModelEvent {
  timestamp: number;
  type: string;
  message?: string;
  name?: string;
  status?: string;
  data?: any;
}

const EventLogPanel: React.FC = () => {
  const [events, setEvents] = useState<ModelEvent[]>([]);
  const scrollRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    // @ts-ignore
    const removeListener = window.electronAPI?.onModelEvent(
      (event: ModelEvent) => {
        setEvents((prev) => {
          const lastEvent = prev[prev.length - 1];
          // Only deduplicate if same type AND same identifying info (name or message)
          // This allows consecutive tool calls with different names to show up
          if (
            lastEvent &&
            lastEvent.type === event.type &&
            lastEvent.name === event.name &&
            lastEvent.message === event.message &&
            event.type !== "raw"
          ) {
            return prev;
          }
          return [...prev, event];
        });
      }
    );

    return () => {
      if (typeof removeListener === "function") removeListener();
    };
  }, []);

  useEffect(() => {
    if (scrollRef.current) {
      scrollRef.current.scrollTop = scrollRef.current.scrollHeight;
    }
  }, [events]);

  const renderEvent = (event: ModelEvent, index: number) => {
    const time = new Date(event.timestamp).toLocaleTimeString([], {
      hour12: false,
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit",
    });

    let content = null;
    switch (event.type) {
      case "tool-call":
        content = (
          <div style={{ color: "var(--color-desert-sand)" }}>
            <strong style={{ opacity: 0.7 }}>TOOL:</strong> {event.name}
          </div>
        );
        break;
      case "interruption":
        content = (
          <div style={{ color: "#FF5252" }}>
            <strong>INTERRUPTED</strong>
          </div>
        );
        break;
      case "audio-start":
        content = (
          <div style={{ color: "var(--color-starry-blue)" }}>
            <strong>AUDIO START</strong>
          </div>
        );
        break;
      case "raw":
        if (event.data?.serverContent?.turnComplete) {
          content = (
            <div
              style={{ color: "rgba(169, 177, 214, 0.4)", fontSize: "0.75rem" }}
            >
              — Turn Complete —
            </div>
          );
        } else if (event.data?.toolCall) {
          content = (
            <div style={{ color: "var(--color-desert-sand)", opacity: 0.8 }}>
              Requesting tool...
            </div>
          );
        }
        break;
      default:
        content = (
          <div style={{ opacity: 0.8 }}>{event.message || "System Event"}</div>
        );
    }

    if (!content) return null;

    return (
      <div
        key={index}
        style={{
          padding: "12px 0",
          borderBottom: "1px solid rgba(169, 177, 214, 0.05)",
          fontSize: "0.8rem",
          fontFamily: "'Outfit', sans-serif",
        }}
      >
        <span
          style={{
            color: "rgba(169, 177, 214, 0.3)",
            marginRight: "12px",
            fontSize: "0.7rem",
          }}
        >
          {time}
        </span>
        {content}
      </div>
    );
  };

  return (
    <div
      style={{
        width: "320px",
        height: "100%",
        backgroundColor: "var(--bg-stardust)",
        borderLeft: "1px solid rgba(65, 157, 255, 0.1)",
        display: "flex",
        flexDirection: "column",
        overflow: "hidden",
      }}
    >
      <div
        style={{
          padding: "24px",
          borderBottom: "1px solid rgba(65, 157, 255, 0.1)",
          fontWeight: 700,
          fontSize: "0.9rem",
          letterSpacing: "0.1em",
          color: "var(--color-starry-blue)",
        }}
      >
        MODEL LOG
      </div>
      <div
        ref={scrollRef}
        style={{
          flex: 1,
          overflowY: "auto",
          padding: "0 24px",
          display: "flex",
          flexDirection: "column",
        }}
      >
        {events.map((event, index) => renderEvent(event, index))}
        {events.length === 0 && (
          <div
            style={{
              color: "rgba(169, 177, 214, 0.2)",
              textAlign: "center",
              marginTop: "40px",
              fontSize: "0.8rem",
            }}
          >
            Listening for events...
          </div>
        )}
      </div>
    </div>
  );
};

export default EventLogPanel;
