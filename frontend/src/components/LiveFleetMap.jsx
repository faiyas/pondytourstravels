import React, { useEffect, useRef, useState, useCallback } from "react";
import L from "leaflet";
import "leaflet/dist/leaflet.css";
import {
  fetchAdminDriverLocations,
  trackCustomerDriverLocation,
} from "../api";
import {
  MapPin,
  RefreshCw,
  Phone,
  MessageCircle,
  Navigation,
  X,
} from "lucide-react";

const PONDY_CENTER = [11.9416, 79.8083];

const STATE_STYLE = {
  on_trip: { bg: "#1d4ed8", label: "On Trip", badge: "bg-blue-500/15 text-blue-700" },
  online: { bg: "#16a34a", label: "Online Free", badge: "bg-green-500/15 text-green-700" },
  idle: { bg: "#d97706", label: "Idle", badge: "bg-amber-500/15 text-amber-700" },
  offline: { bg: "#64748b", label: "Offline", badge: "bg-muted text-muted-foreground" },
};

const cleanPhoneForWa = (phone) => {
  if (!phone) return "";
  let digits = String(phone).replace(/[^0-9]/g, "");
  if (digits.length === 11 && digits.startsWith("0")) digits = digits.slice(1);
  if (digits.length === 10) digits = "91" + digits;
  return digits;
};

const formatAgo = (secondsAgo) => {
  if (secondsAgo === null || secondsAgo === undefined) return "No GPS yet";
  const s = Number(secondsAgo);
  if (s < 60) return `${s}s ago`;
  if (s < 3600) return `${Math.floor(s / 60)}m ago`;
  return `${Math.floor(s / 3600)}h ago`;
};

function LeafletCanvas({ markers, center = PONDY_CENTER, zoom = 11, heightClass = "h-[400px]", onMarkerSelect }) {
  const containerRef = useRef(null);
  const mapRef = useRef(null);
  const layerGroupRef = useRef(null);

  useEffect(() => {
    if (!containerRef.current || mapRef.current) return;
    const map = L.map(containerRef.current).setView(center, zoom);
    L.tileLayer("https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png", {
      attribution: "&copy; OpenStreetMap contributors",
      maxZoom: 19,
    }).addTo(map);
    const group = L.layerGroup().addTo(map);
    mapRef.current = map;
    layerGroupRef.current = group;

    return () => {
      map.remove();
      mapRef.current = null;
      layerGroupRef.current = null;
    };
  }, []);

  useEffect(() => {
    const group = layerGroupRef.current;
    const map = mapRef.current;
    if (!group || !map) return;

    group.clearLayers();
    const validPoints = [];

    markers.forEach((m) => {
      if (m.latitude == null || m.longitude == null) return;
      const latlng = [Number(m.latitude), Number(m.longitude)];
      validPoints.push(latlng);
      const style = STATE_STYLE[m.liveState] || STATE_STYLE.offline;

      const icon = L.divIcon({
        className: "pondy-cab-pin",
        html: `<div style="display:flex;flex-direction:column;align-items:center;transform:translate(-50%,-100%);">
          <div style="background:#ffffff;color:${style.bg};border:2px solid ${style.bg};border-radius:8px;padding:2px 7px;font-size:11px;font-weight:800;white-space:nowrap;box-shadow:0 2px 6px rgba(0,0,0,0.22);">
            ${String(m.label || "Cab").replace(/</g, "&lt;")}
          </div>
          <div style="width:12px;height:12px;border-radius:9999px;background:${style.bg};border:2px solid #fff;margin-top:2px;box-shadow:0 1px 4px rgba(0,0,0,0.35);"></div>
        </div>`,
        iconSize: [0, 0],
      });

      const marker = L.marker(latlng, { icon }).addTo(group);
      if (m.popupHtml) {
        marker.bindPopup(m.popupHtml);
      }
      if (onMarkerSelect) {
        marker.on("click", () => onMarkerSelect(m.raw));
      }
    });

    if (validPoints.length === 1) {
      map.setView(validPoints[0], 14);
    }
  }, [markers, onMarkerSelect]);

  return (
    <div
      ref={containerRef}
      className={`w-full ${heightClass} rounded-2xl border border-border overflow-hidden z-0`}
    />
  );
}

export function AdminLiveFleetMapTab() {
  const [drivers, setDrivers] = useState([]);
  const [loading, setLoading] = useState(true);
  const [onlineOnly, setOnlineOnly] = useState(false);
  const [selectedDriver, setSelectedDriver] = useState(null);

  const loadLocations = useCallback(async (silent = false) => {
    if (!silent) setLoading(true);
    const res = await fetchAdminDriverLocations(onlineOnly);
    if (res?.success && Array.isArray(res.drivers)) {
      setDrivers(res.drivers);
    }
    setLoading(false);
  }, [onlineOnly]);

  useEffect(() => {
    loadLocations();
    const timer = setInterval(() => loadLocations(true), 10000);
    return () => clearInterval(timer);
  }, [loadLocations]);

  const onlineFreeCount = drivers.filter((d) => d.liveState === "online").length;
  const onTripCount = drivers.filter((d) => d.liveState === "on_trip").length;

  const markers = drivers
    .filter((d) => d.latitude != null && d.longitude != null)
    .map((d) => ({
      id: d.id,
      latitude: d.latitude,
      longitude: d.longitude,
      liveState: d.liveState,
      label: `${d.name.split(" ")[0]} • ${d.vehicleNumber || "Cab"}`,
      popupHtml: `<strong>${d.name}</strong><br/>${d.vehicleModel || "Cab"} (${d.vehicleNumber || "-"})<br/>Updated ${formatAgo(d.secondsAgo)}`,
      raw: d,
    }));

  return (
    <div className="space-y-4 animate-fade-in">
      <div className="bg-card border border-border rounded-2xl p-4 flex flex-wrap items-center justify-between gap-3">
        <div className="flex flex-wrap items-center gap-2">
          <span className="px-3 py-1 rounded-full bg-green-500/15 text-green-700 dark:text-green-400 text-xs font-black">
            Online Free: {onlineFreeCount}
          </span>
          <span className="px-3 py-1 rounded-full bg-blue-500/15 text-blue-700 dark:text-blue-400 text-xs font-black">
            On Trip: {onTripCount}
          </span>
          <span className="px-3 py-1 rounded-full bg-muted text-muted-foreground text-xs font-bold">
            Mapped Cabs: {markers.length} / {drivers.length}
          </span>
        </div>

        <div className="flex items-center gap-2">
          <label className="flex items-center gap-1.5 text-xs font-bold cursor-pointer bg-muted px-3 py-1.5 rounded-xl">
            <input
              type="checkbox"
              checked={onlineOnly}
              onChange={(e) => setOnlineOnly(e.target.checked)}
              className="rounded"
            />
            <span>Online Only</span>
          </label>

          <button
            type="button"
            onClick={() => loadLocations(false)}
            disabled={loading}
            className="px-3 py-1.5 rounded-xl bg-primary/10 hover:bg-primary/20 text-primary text-xs font-black flex items-center gap-1.5"
          >
            <RefreshCw className={`w-3.5 h-3.5 ${loading ? "animate-spin" : ""}`} />
            <span>Refresh GPS</span>
          </button>
        </div>
      </div>

      <div className="grid lg:grid-cols-3 gap-4">
        <div className="lg:col-span-2 bg-card border border-border rounded-2xl p-3 space-y-3">
          <LeafletCanvas
            markers={markers}
            center={PONDY_CENTER}
            zoom={11}
            heightClass="h-[430px]"
            onMarkerSelect={(d) => setSelectedDriver(d)}
          />
          {selectedDriver && (
            <div className="p-3.5 rounded-xl bg-muted/60 border border-border flex flex-col sm:flex-row sm:items-center justify-between gap-3">
              <div>
                <p className="text-sm font-black text-foreground">
                  {selectedDriver.name} • {selectedDriver.vehicleModel || "Cab"} ({selectedDriver.vehicleNumber || "-"})
                </p>
                <p className="text-xs text-muted-foreground font-semibold">
                  Speed: {selectedDriver.speedKmh ?? 0} km/h • Last GPS: {formatAgo(selectedDriver.secondsAgo)}
                  {selectedDriver.accuracyMeters != null ? ` • Accuracy ±${selectedDriver.accuracyMeters}m` : ""}
                  {selectedDriver.isStale ? " • Stale (>5m)" : ""}
                </p>
                {selectedDriver.activeTrip && (
                  <p className="text-xs font-black text-primary mt-0.5">
                    Active Trip {selectedDriver.activeTrip.bookingId}: {selectedDriver.activeTrip.pickup} ➔ {selectedDriver.activeTrip.drop}
                  </p>
                )}
              </div>
              <div className="flex items-center gap-2">
                <a
                  href={`tel:${selectedDriver.phone}`}
                  className="px-3 py-1.5 rounded-xl bg-primary text-primary-foreground text-xs font-black flex items-center gap-1"
                >
                  <Phone className="w-3.5 h-3.5" />
                  <span>Call</span>
                </a>
                <a
                  href={`https://wa.me/${cleanPhoneForWa(selectedDriver.phone)}`}
                  target="_blank"
                  rel="noreferrer"
                  className="px-3 py-1.5 rounded-xl bg-green-600 text-white text-xs font-black flex items-center gap-1"
                >
                  <MessageCircle className="w-3.5 h-3.5" />
                  <span>WhatsApp</span>
                </a>
              </div>
            </div>
          )}
        </div>

        <div className="bg-card border border-border rounded-2xl p-3 space-y-2 max-h-[520px] overflow-y-auto">
          <h3 className="text-xs font-black uppercase text-muted-foreground px-1">
            Driver Live Telemetry (Auto-refresh 10s)
          </h3>
          {drivers.length === 0 ? (
            <p className="text-xs text-muted-foreground p-4 text-center">No drivers registered yet.</p>
          ) : (
            drivers.map((d) => {
              const st = STATE_STYLE[d.liveState] || STATE_STYLE.offline;
              const hasCoords = d.latitude != null && d.longitude != null;
              return (
                <button
                  key={d.id}
                  type="button"
                  onClick={() => setSelectedDriver(d)}
                  className="w-full text-left p-3 rounded-xl bg-muted/50 hover:bg-muted border border-border/70 transition-colors space-y-1"
                >
                  <div className="flex items-center justify-between gap-2">
                    <span className="font-black text-xs text-foreground truncate">{d.name}</span>
                    <span className={`text-[10px] font-black uppercase px-2 py-0.5 rounded-full ${st.badge}`}>
                      {st.label}
                    </span>
                  </div>
                  <p className="text-[11px] text-muted-foreground font-semibold">
                    {d.vehicleNumber || "No Cab"} • {hasCoords ? `GPS ${formatAgo(d.secondsAgo)}` : "App GPS not opened"}
                  </p>
                  {d.activeTrip && (
                    <p className="text-[10px] font-bold text-primary truncate">
                      {d.activeTrip.bookingId}: {d.activeTrip.pickup} ➔ {d.activeTrip.drop}
                    </p>
                  )}
                </button>
              );
            })
          )}
        </div>
      </div>
    </div>
  );
}

export function CustomerLiveTrackModal({ bookingId, bookingCode, onClose }) {
  const [trackData, setTrackData] = useState(null);
  const [loading, setLoading] = useState(true);

  const loadTrack = useCallback(async () => {
    const res = await trackCustomerDriverLocation(bookingId);
    setTrackData(res);
    setLoading(false);
  }, [bookingId]);

  useEffect(() => {
    loadTrack();
    const timer = setInterval(loadTrack, 10000);
    return () => clearInterval(timer);
  }, [loadTrack]);

  const markers = trackData?.canTrack
    ? [
        {
          id: bookingId,
          latitude: trackData.latitude,
          longitude: trackData.longitude,
          liveState: "on_trip",
          label: trackData.vehicleNumber || trackData.driverName || "Your Cab",
          popupHtml: `<strong>${trackData.driverName || "Driver"}</strong><br/>${trackData.vehicleNumber || ""}`,
        },
      ]
    : [];

  return (
    <div
      className="fixed inset-0 z-50 bg-black/60 backdrop-blur-sm flex items-center justify-center p-4"
      onClick={onClose}
    >
      <div
        className="bg-card border border-border rounded-3xl p-5 max-w-lg w-full shadow-2xl space-y-3"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex items-center justify-between border-b border-border pb-3">
          <div>
            <h3 className="text-base font-black text-foreground flex items-center gap-2">
              <Navigation className="w-4 h-4 text-primary" />
              <span>Live Cab Tracking • {bookingCode}</span>
            </h3>
            {trackData?.driverName && (
              <p className="text-xs text-muted-foreground font-semibold">
                Driver: {trackData.driverName} ({trackData.vehicleNumber || "Assigned"})
              </p>
            )}
          </div>
          <button type="button" onClick={onClose} className="p-1.5 rounded-lg hover:bg-muted">
            <X className="w-4 h-4" />
          </button>
        </div>

        {loading ? (
          <div className="py-12 text-center text-xs font-bold text-muted-foreground">
            Fetching live cab coordinates...
          </div>
        ) : trackData?.canTrack ? (
          <div className="space-y-2">
            <LeafletCanvas markers={markers} zoom={14} heightClass="h-[320px]" />
            <div className="flex items-center justify-between text-xs font-bold text-muted-foreground px-1">
              <span>Speed: {trackData.speedKmh ?? 0} km/h</span>
              <span>Auto-updates every 10s</span>
            </div>
          </div>
        ) : (
          <div className="py-10 text-center space-y-2">
            <MapPin className="w-8 h-8 text-muted-foreground mx-auto" />
            <p className="text-sm font-bold text-foreground">Live GPS Waiting</p>
            <p className="text-xs text-muted-foreground max-w-xs mx-auto">
              Your driver's live location will appear here as soon as they open the Driver App or Web Portal on duty.
            </p>
          </div>
        )}
      </div>
    </div>
  );
}
