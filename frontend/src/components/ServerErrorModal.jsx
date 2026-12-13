import React, { useEffect, useRef, useState } from "react";
import { AlertTriangle, Phone, MessageCircle, RefreshCw, X } from "lucide-react";

export default function ServerErrorModal() {
  const [errorInfo, setErrorInfo] = useState(null);
  const lastShownAt = useRef(0);

  useEffect(() => {
    const handler = (ev) => {
      const now = Date.now();
      // Debounce rapid simultaneous failing requests so only one popup shows
      if (now - lastShownAt.current < 4000) return;
      lastShownAt.current = now;
      setErrorInfo({
        message:
          ev.detail?.message ||
          "Unable to reach the Pondy Tours Server. Please try again or contact Admin directly.",
        status: ev.detail?.status || null,
      });
    };
    window.addEventListener("pondy:server-error", handler);
    return () => window.removeEventListener("pondy:server-error", handler);
  }, []);

  if (!errorInfo) return null;

  return (
    <div className="fixed inset-0 z-[100] bg-black/60 backdrop-blur-sm flex items-center justify-center p-4 animate-fade-in">
      <div className="bg-card border border-border rounded-3xl p-6 max-w-md w-full shadow-2xl space-y-4">
        <div className="flex items-start justify-between gap-3">
          <div className="flex items-center gap-3">
            <div className="w-11 h-11 rounded-2xl bg-destructive/15 flex items-center justify-center shrink-0">
              <AlertTriangle className="w-6 h-6 text-destructive" />
            </div>
            <div>
              <h3 className="text-base font-black text-foreground">
                Server Connection Issue
              </h3>
              {errorInfo.status && (
                <p className="text-[11px] font-bold text-destructive">
                  Error Code: {errorInfo.status}
                </p>
              )}
            </div>
          </div>
          <button
            type="button"
            onClick={() => setErrorInfo(null)}
            className="p-1.5 rounded-lg text-muted-foreground hover:text-foreground hover:bg-muted"
            aria-label="Close"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        <p className="text-xs sm:text-sm text-muted-foreground leading-relaxed">
          {errorInfo.message} Please try reloading or contact our 24/7 Admin & Dispatch Desk immediately.
        </p>

        <div className="grid grid-cols-1 sm:grid-cols-2 gap-2 pt-1">
          <a
            href="tel:+916374070342"
            className="py-2.5 px-3 rounded-xl bg-primary text-primary-foreground text-xs font-black flex items-center justify-center gap-1.5"
          >
            <Phone className="w-3.5 h-3.5" />
            <span>Call 63740 70342</span>
          </a>
          <a
            href="tel:+919025232453"
            className="py-2.5 px-3 rounded-xl bg-indigo-600 text-white text-xs font-black flex items-center justify-center gap-1.5"
          >
            <Phone className="w-3.5 h-3.5" />
            <span>Support 90252 32453</span>
          </a>
        </div>

        <a
          href="https://wa.me/916374070342?text=Hello%20Admin%2C%20I%20am%20facing%20a%20server%20issue%20on%20Pondy%20Tours%20%26%20Travels."
          target="_blank"
          rel="noopener noreferrer"
          className="w-full py-2.5 px-3 rounded-xl bg-green-600 hover:bg-green-700 text-white text-xs font-black flex items-center justify-center gap-1.5"
        >
          <MessageCircle className="w-4 h-4" />
          <span>WhatsApp Admin Support</span>
        </a>

        <div className="flex gap-2 pt-1 border-t border-border">
          <button
            type="button"
            onClick={() => window.location.reload()}
            className="flex-1 py-2.5 px-3 rounded-xl border border-border bg-muted/60 hover:bg-muted text-foreground text-xs font-black flex items-center justify-center gap-1.5"
          >
            <RefreshCw className="w-3.5 h-3.5" />
            <span>Retry</span>
          </button>
          <button
            type="button"
            onClick={() => setErrorInfo(null)}
            className="px-4 py-2.5 rounded-xl border border-border text-muted-foreground hover:text-foreground text-xs font-bold"
          >
            Dismiss
          </button>
        </div>
      </div>
    </div>
  );
}
