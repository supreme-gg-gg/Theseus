import React, { useEffect, useState } from "react";
import ReactMarkdown from "react-markdown";

interface ResearchItem {
  title: string;
  data: string;
  source_url: string;
  image_url?: string;
  timestamp: number;
}

interface ResearchFeedProps {
  onOpenUrl: (url: string, title?: string) => void;
}

const ResearchFeed: React.FC<ResearchFeedProps> = ({ onOpenUrl }) => {
  const [cards, setCards] = useState<ResearchItem[]>([]);

  useEffect(() => {
    // @ts-ignore
    const removeResearchListener = window.electronAPI?.onResearchData(
      (data: ResearchItem) => {
        const newItem: ResearchItem = {
          ...data,
          timestamp: Date.now(),
        };
        setCards((prev) => [newItem, ...prev]);
      }
    );

    return () => {
      if (typeof removeResearchListener === "function")
        removeResearchListener();
    };
  }, []);

  return (
    <div style={{ display: "flex", flexDirection: "column", gap: "24px" }}>
      <h2
        style={{
          margin: "0 0 8px 0",
          fontSize: "1.2rem",
          color: "var(--color-desert-sand)",
          letterSpacing: "0.05em",
        }}
      >
        LIVE RESEARCH FEED
      </h2>
      {cards.map((card, index) => (
        <div
          key={index}
          style={{
            padding: "24px",
            backgroundColor: "rgba(36, 40, 59, 0.6)",
            borderRadius: "16px",
            border: "1px solid rgba(224, 201, 166, 0.15)",
            boxShadow: "0 8px 32px rgba(0, 0, 0, 0.2)",
            backdropFilter: "blur(8px)",
            transition: "transform 0.2s ease",
          }}
        >
          <h3
            style={{
              margin: "0 0 12px 0",
              color: "var(--color-starry-blue)",
              fontSize: "1.1rem",
            }}
          >
            {card.title}
          </h3>

          {card.image_url && (
            <div
              style={{
                marginBottom: "16px",
                borderRadius: "8px",
                overflow: "hidden",
              }}
            >
              <img
                src={card.image_url}
                alt={card.title}
                style={{
                  width: "100%",
                  maxHeight: "300px",
                  objectFit: "cover",
                  display: "block",
                }}
              />
            </div>
          )}

          <div
            style={{
              margin: "0 0 16px 0",
              lineHeight: "1.6",
              fontSize: "0.95rem",
              color: "#A9B1D6",
            }}
          >
            <ReactMarkdown
              components={{
                p: ({ node, ...props }) => (
                  <p style={{ margin: "0 0 8px 0" }} {...props} />
                ),
                ul: ({ node, ...props }) => (
                  <ul
                    style={{ paddingLeft: "20px", margin: "0 0 8px 0" }}
                    {...props}
                  />
                ),
                ol: ({ node, ...props }) => (
                  <ol
                    style={{ paddingLeft: "20px", margin: "0 0 8px 0" }}
                    {...props}
                  />
                ),
                li: ({ node, ...props }) => (
                  <li style={{ marginBottom: "4px" }} {...props} />
                ),
                strong: ({ node, ...props }) => (
                  <strong
                    style={{ color: "var(--color-desert-sand)" }}
                    {...props}
                  />
                ),
                a: ({ node, ...props }) => (
                  <a
                    style={{
                      color: "var(--color-starry-blue)",
                      textDecoration: "underline",
                    }}
                    {...props}
                  />
                ),
              }}
            >
              {card.data}
            </ReactMarkdown>
          </div>

          <div style={{ display: "flex", flexWrap: "wrap", gap: "12px" }}>
            {card.source_url.split(",").map((url, i) => {
              const trimmedUrl = url.trim();
              if (!trimmedUrl) return null;
              const fullUrl = trimmedUrl.startsWith("http")
                ? trimmedUrl
                : `https://${trimmedUrl}`;
              return (
                <button
                  key={i}
                  onClick={() => onOpenUrl(fullUrl, card.title)}
                  style={{
                    color: "var(--color-desert-sand)",
                    fontSize: "0.85rem",
                    textDecoration: "none",
                    fontWeight: 600,
                    display: "inline-flex",
                    alignItems: "center",
                    gap: "4px",
                    backgroundColor: "rgba(224, 201, 166, 0.1)",
                    padding: "4px 12px",
                    borderRadius: "8px",
                    border: "1px solid rgba(224, 201, 166, 0.2)",
                    transition: "all 0.2s ease",
                    cursor: "pointer",
                  }}
                  onMouseOver={(e) =>
                    (e.currentTarget.style.backgroundColor =
                      "rgba(224, 201, 166, 0.2)")
                  }
                  onMouseOut={(e) =>
                    (e.currentTarget.style.backgroundColor =
                      "rgba(224, 201, 166, 0.1)")
                  }
                >
                  VIEW SOURCE {card.source_url.includes(",") ? i + 1 : ""} →
                </button>
              );
            })}
          </div>
          <div style={{ fontSize: "0.8em", color: "#888", marginTop: "10px" }}>
            {new Date(card.timestamp).toLocaleTimeString()}
          </div>
        </div>
      ))}
      {cards.length === 0 && (
        <div
          style={{
            padding: "40px",
            textAlign: "center",
            color: "rgba(169, 177, 214, 0.4)",
            border: "2px dashed rgba(169, 177, 214, 0.1)",
            borderRadius: "16px",
          }}
        >
          Waiting for research findings...
        </div>
      )}
    </div>
  );
};

export default ResearchFeed;
