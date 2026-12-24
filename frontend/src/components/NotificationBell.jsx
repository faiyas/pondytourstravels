import React, { useState, useEffect, useCallback } from "react";
import { Bell, CheckCheck, X } from "lucide-react";
import { fetchNotifications, markNotificationsRead } from "../api";

export default function NotificationBell({ role }) {
  const [open, setOpen] = useState(false);
  const [items, setItems] = useState([]);
  const [unread, setUnread] = useState(0);

  const load = useCallback(async () => {
    const res = await fetchNotifications(role);
    if (res?.success) {
      setItems(Array.isArray(res.notifications) ? res.notifications : []);
      setUnread(res.unreadCount || 0);
    }
  }, [role]);

  useEffect(() => {
    load();
    const t = setInterval(load, 30000);
    return () => clearInterval(t);
  }, [load]);

  const handleMarkAll = async () => {
    await markNotificationsRead(role);
    setUnread(0);
    setItems((prev) => (Array.isArray(prev) ? prev : []).map((n) => ({ ...n, isRead: true })));
  };

  return (
    <div className="relative">
      <button
        type="button"
        onClick={() => {
          setOpen((v) => !v);
          if (!open) load();
        }}
        className="relative p-2 rounded-lg text-muted-foreground hover:text-foreground hover:bg-muted transition-colors"
        title="Notifications"
      >
        <Bell className="w-4 h-4" />
        {unread > 0 && (
          <span className="absolute -top-0.5 -right-0.5 min-w-[16px] h-4 px-1 rounded-full bg-destructive text-white text-[9px] font-black flex items-center justify-center">
            {unread > 9 ? "9+" : unread}
          </span>
        )}
      </button>

      {open && (
        <div className="fixed sm:absolute right-2 sm:right-0 top-14 sm:top-10 z-50 w-80 max-w-[92vw] bg-card border border-border rounded-2xl shadow-2xl overflow-hidden animate-fade-in">
          <div className="px-4 py-3 border-b border-border flex items-center justify-between bg-muted/40">
            <span className="text-xs font-black text-foreground uppercase tracking-wider">
              Notifications ({unread} unread)
            </span>
            <div className="flex items-center gap-1">
              {unread > 0 && (
                <button
                  type="button"
                  onClick={handleMarkAll}
                  className="text-[10px] font-black text-primary hover:underline flex items-center gap-1 px-2 py-1"
                >
                  <CheckCheck className="w-3 h-3" />
                  <span>Mark Read</span>
                </button>
              )}
              <button
                type="button"
                onClick={() => setOpen(false)}
                className="p-1 rounded-lg text-muted-foreground hover:text-foreground"
              >
                <X className="w-3.5 h-3.5" />
              </button>
            </div>
          </div>
          <div className="max-h-72 overflow-y-auto divide-y divide-border">
            {items.length === 0 ? (
              <p className="p-6 text-center text-xs text-muted-foreground font-semibold">
                No notifications yet.
              </p>
            ) : (
              items.map((n) => (
                <div
                  key={n.id}
                  className={`p-3 text-xs space-y-1 ${n.isRead ? "opacity-75" : "bg-primary/5"}`}
                >
                  <div className="flex items-center justify-between gap-2">
                    <span className="font-black text-foreground">{n.title}</span>
                    {!n.isRead && (
                      <span className="w-2 h-2 rounded-full bg-primary shrink-0" />
                    )}
                  </div>
                  <p className="text-[11px] text-muted-foreground leading-snug">
                    {n.message}
                  </p>
                </div>
              ))
            )}
          </div>
        </div>
      )}
    </div>
  );
}
