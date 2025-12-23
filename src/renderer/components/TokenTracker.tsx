import React, { useEffect, useState } from "react";

const TokenTracker: React.FC = () => {
  const [tokens, setTokens] = useState(0);
  const [cost, setCost] = useState(0);

  useEffect(() => {
    const removeListener = window.electronAPI?.onTokenUpdate((data: any) => {
      setTokens(data.usageMetadata.totalTokenCount || 0);
      setCost((prev) => prev + data.costs.inputCost + data.costs.outputCost);
    });

    return () => {
      if (typeof removeListener === "function") removeListener();
    };
  }, []);

  return (
    <div
      style={{
        display: "flex",
        gap: "24px",
        fontSize: "0.9rem",
        fontWeight: 600,
        color: "var(--text-main)",
        backgroundColor: "rgba(36, 40, 59, 0.4)",
        padding: "8px 20px",
        borderRadius: "12px",
        border: "1px solid rgba(65, 157, 255, 0.1)",
      }}
    >
      <div style={{ display: "flex", gap: "8px" }}>
        <span style={{ opacity: 0.6 }}>TOKENS:</span>
        <span style={{ color: "var(--color-starry-blue)" }}>
          {tokens.toLocaleString()}
        </span>
      </div>
      <div style={{ display: "flex", gap: "8px" }}>
        <span style={{ opacity: 0.6 }}>COST:</span>
        <span style={{ color: "var(--color-desert-sand)" }}>
          ${cost.toFixed(4)}
        </span>
      </div>
    </div>
  );
};

export default TokenTracker;
