import React, { useState, useEffect, useCallback } from "react";
import { useNavigate, Link } from "react-router-dom";
import { toast } from "sonner";
import NotificationBell from "../../components/NotificationBell";
import {
  fetchDriverProfile,
  fetchDriverDuties,
  updateDriverDutyStatus,
  updateDriverLiveLocation,
  clearDriverSession,
  isDriverLoggedIn,
} from "../../api";
import {
  Car,
  Phone,
  MapPin,
  Calendar,
  Clock,
  CheckCircle2,
  AlertCircle,
  LogOut,
  RefreshCw,
  MessageCircle,
  ShieldCheck,
  Star,
  Layers,
  ArrowRight,
  Users,
  Luggage,
  IndianRupee,
  X,
  Play,
  Receipt,
  Navigation,
} from "lucide-react";

const roundInr = (val) => Math.max(0, Math.round(Number(val) || 0));
const formatInr = (val) => `₹${roundInr(val).toLocaleString("en-IN")}`;

const cleanPhoneForWhatsApp = (phone) => {
  if (!phone) return "";
  let digits = String(phone).replace(/[^0-9]/g, "");
  if (digits.length === 11 && digits.startsWith("0")) digits = digits.slice(1);
  if (digits.length === 10) digits = "91" + digits;
  return digits;
};

export default function DriverDashboard() {
  const navigate = useNavigate();
  const [driver, setDriver] = useState(null);
  const [duties, setDuties] = useState([]);
  const [isEligible, setIsEligible] = useState(false);
  const [loading, setLoading] = useState(true);
  const [refreshing, setRefreshing] = useState(false);
  const [dutyFilter, setDutyFilter] = useState("active"); // 'active' | 'completed' | 'all'

  // Live GPS Sharing State (broadcasts while Driver portal is open)
  const [gpsEnabled, setGpsEnabled] = useState(true);
  const [gpsState, setGpsState] = useState({
    tracking: false,
    lat: null,
    lng: null,
    lastAt: null,
    error: "",
  });

  // Start Trip Modal State (Base Fare + Driver Allowance)
  const [startingDuty, setStartingDuty] = useState(null);
  const [startBaseFare, setStartBaseFare] = useState(0);
  const [startAllowance, setStartAllowance] = useState(0);
  const [submittingStart, setSubmittingStart] = useState(false);

  // Close Trip Settlement Modal State (Toll + Other Charges)
  const [closingDuty, setClosingDuty] = useState(null);
  const [tollCharges, setTollCharges] = useState("0");
  const [otherCharges, setOtherCharges] = useState("0");
  const [otherChargesNote, setOtherChargesNote] = useState("");
  const [submittingClose, setSubmittingClose] = useState(false);

  const loadData = useCallback(async () => {
    setRefreshing(true);
    const profileRes = await fetchDriverProfile();
    if (profileRes.success && profileRes.driver) {
      setDriver(profileRes.driver);
      if (profileRes.driver.onboardingStep < 5) {
        navigate("/driver/onboarding");
        return;
      }
    } else {
      clearDriverSession();
      navigate("/driver/login");
      return;
    }

    const dutyRes = await fetchDriverDuties();
    if (dutyRes.success) {
      setIsEligible(dutyRes.isEligible);
      setDuties(dutyRes.duties || []);
    }
    setLoading(false);
    setRefreshing(false);
  }, [navigate]);

  useEffect(() => {
    if (!isDriverLoggedIn()) {
      navigate("/driver/login");
      return;
    }
    loadData();
  }, [navigate, loadData]);

  // Broadcast driver GPS while web portal is open and toggle is enabled
  useEffect(() => {
    if (!isDriverLoggedIn() || !driver || !gpsEnabled) {
      return;
    }
    if (!("geolocation" in navigator)) {
      setGpsState((prev) => ({
        ...prev,
        tracking: false,
        error: "Browser geolocation not supported.",
      }));
      return;
    }

    const pushPing = () => {
      if (document.visibilityState === "hidden") return;
      navigator.geolocation.getCurrentPosition(
        async (pos) => {
          const { latitude, longitude, heading, speed } = pos.coords;
          const speedKmh = speed != null ? Math.max(0, speed * 3.6) : 0;
          await updateDriverLiveLocation({
            latitude,
            longitude,
            heading: heading ?? 0,
            speedKmh,
            isOnline: true,
          });
          setGpsState({
            tracking: true,
            lat: latitude,
            lng: longitude,
            lastAt: new Date().toLocaleTimeString(),
            error: "",
          });
        },
        (err) => {
          setGpsState((prev) => ({
            ...prev,
            tracking: false,
            error:
              err.code === 1
                ? "Allow browser location permission so Dispatch Admin can track your cab."
                : "Unable to read GPS coordinates.",
          }));
        },
        { enableHighAccuracy: true, timeout: 10000, maximumAge: 10000 }
      );
    };

    pushPing();
    const timer = setInterval(pushPing, 15000);
    const onUnload = () => {
      updateDriverLiveLocation({ isOnline: false });
    };
    window.addEventListener("pagehide", onUnload);

    return () => {
      clearInterval(timer);
      window.removeEventListener("pagehide", onUnload);
    };
  }, [driver, gpsEnabled]);

  const handleToggleGps = async () => {
    if (gpsEnabled) {
      setGpsEnabled(false);
      setGpsState((prev) => ({ ...prev, tracking: false }));
      await updateDriverLiveLocation({ isOnline: false });
      toast.info("Live GPS sharing paused");
    } else {
      setGpsEnabled(true);
      toast.success("Live GPS sharing enabled");
    }
  };

  const handleOpenStartModal = (duty) => {
    setStartingDuty(duty);
    setStartBaseFare(roundInr(duty.baseFare ?? duty.actualFare ?? 0));
    setStartAllowance(roundInr(duty.driverAllowance ?? 0));
  };

  const handleConfirmStartTrip = async (e) => {
    e.preventDefault();
    if (!startingDuty) return;
    setSubmittingStart(true);
    try {
      const res = await updateDriverDutyStatus(startingDuty.id, "in_progress", {
        baseFare: roundInr(startBaseFare),
        driverAllowance: roundInr(startAllowance),
      });
      if (res.success) {
        toast.success("Journey started! Trip marked In Progress.");
        setStartingDuty(null);
        loadData();
      } else {
        toast.error(res.error || "Failed to start journey");
      }
    } catch {
      toast.error("Network error while starting journey");
    } finally {
      setSubmittingStart(false);
    }
  };

  const handleOpenCloseModal = (duty) => {
    setClosingDuty(duty);
    setTollCharges(String(roundInr(duty.tollCharges ?? 0)));
    setOtherCharges(String(roundInr(duty.otherCharges ?? 0)));
    setOtherChargesNote(duty.otherChargesNote || "");
  };

  const handleConfirmCloseTrip = async (e) => {
    e.preventDefault();
    if (!closingDuty) return;
    setSubmittingClose(true);
    try {
      const res = await updateDriverDutyStatus(closingDuty.id, "completed", {
        tollCharges: roundInr(tollCharges),
        otherCharges: roundInr(otherCharges),
        otherChargesNote: otherChargesNote.trim(),
      });
      if (res.success) {
        toast.success("Trip closed & final billing saved!");
        setClosingDuty(null);
        loadData();
      } else {
        toast.error(res.error || "Failed to close trip");
      }
    } catch {
      toast.error("Network error while closing trip");
    } finally {
      setSubmittingClose(false);
    }
  };

  const handleLogout = async () => {
    await updateDriverLiveLocation({ isOnline: false });
    clearDriverSession();
    toast.success("Logged out successfully");
    navigate("/driver/login");
  };

  const filteredDuties = duties.filter((d) => {
    if (dutyFilter === "active") return d.status !== "completed";
    if (dutyFilter === "completed") return d.status === "completed";
    return true;
  });

  if (loading) {
    return (
      <div className="min-h-screen bg-background flex items-center justify-center">
        <div className="text-center space-y-2">
          <Car className="w-8 h-8 text-primary animate-bounce mx-auto" />
          <p className="text-xs font-bold text-muted-foreground">Loading dispatch duties...</p>
        </div>
      </div>
    );
  }

  const isRejected = driver?.status === "rejected";

  // Live totals for Close Trip modal
  const closeBase = roundInr(closingDuty?.baseFare ?? 0);
  const closeAllowance = roundInr(closingDuty?.driverAllowance ?? 0);
  const closeToll = roundInr(tollCharges);
  const closeOther = roundInr(otherCharges);
  const closeAdvance = roundInr(closingDuty?.advancePaid ?? 0);
  const closeFinalTotal = closeBase + closeAllowance + closeToll + closeOther;
  const closeBalance = Math.max(0, closeFinalTotal - closeAdvance);

  return (
    <div className="min-h-screen bg-slate-50 dark:bg-slate-950 flex flex-col font-sans">
      {/* Top Navbar */}
      <header className="bg-card border-b border-border sticky top-0 z-40 backdrop-blur-md">
        <div className="container mx-auto px-4 py-3 flex items-center justify-between max-w-4xl">
          <div className="flex items-center gap-2.5">
            <img
              src="/images/logo/light.png?v=2"
              alt="Pondy Tours Logo"
              className="w-9 h-9 rounded-full object-cover shadow-sm shrink-0"
            />
            <div>
              <h1 className="text-sm font-black uppercase tracking-tight text-foreground flex items-center gap-2">
                <span>Pondy RideCircle</span>
                <span className="text-[10px] px-2 py-0.5 rounded-full bg-primary/10 text-primary font-bold">
                  Driver Portal
                </span>
              </h1>
              <p className="text-[10px] text-muted-foreground font-semibold">
                Hi, {driver?.name} • {driver?.phone}
              </p>
            </div>
          </div>

          <div className="flex items-center gap-2">
            <NotificationBell role="driver" />
            <button
              onClick={loadData}
              disabled={refreshing}
              className="p-2 rounded-xl border border-border text-muted-foreground hover:text-foreground"
              title="Refresh"
            >
              <RefreshCw className={`w-3.5 h-3.5 ${refreshing ? "animate-spin" : ""}`} />
            </button>
            <button
              onClick={handleLogout}
              className="p-2 text-muted-foreground hover:text-destructive rounded-xl transition-colors"
              title="Logout"
            >
              <LogOut className="w-4 h-4" />
            </button>
          </div>
        </div>
      </header>

      {/* Main Content */}
      <main className="container mx-auto px-4 py-5 flex-1 max-w-4xl space-y-4">
        {driver?.complianceStatus && driver.complianceStatus !== "ok" && Array.isArray(driver?.alerts) && driver.alerts.length > 0 && (
          <div
            className={`rounded-2xl p-4 border text-xs font-bold flex items-start gap-2.5 ${
              driver.complianceStatus === "expired"
                ? "bg-red-500/10 border-red-500/30 text-red-700"
                : "bg-amber-500/10 border-amber-500/30 text-amber-700"
            }`}
          >
            <span className="text-base leading-none">⚠️</span>
            <div>
              <p className="font-black uppercase tracking-wider text-[11px]">
                {driver.complianceStatus === "expired" ? "Document Expired — Renewal Required" : "Document Expiry Reminder"}
              </p>
              <p className="mt-1 font-semibold">
                {driver.alerts.map((a) => a.message || `${a.label} (${a.expiry})`).join(" • ")}
              </p>
            </div>
          </div>
        )}
        {/* Driver Quick Status Card */}
        <div className="bg-card border border-border rounded-2xl p-4 shadow-sm flex flex-col sm:flex-row sm:items-center justify-between gap-3">
          <div className="flex items-center gap-3">
            <div className="w-12 h-12 rounded-2xl bg-primary/10 text-primary flex items-center justify-center font-black text-lg">
              {driver?.name ? driver.name.charAt(0) : "D"}
            </div>
            <div>
              <h2 className="text-base font-black text-foreground">{driver?.name}</h2>
              <p className="text-xs text-muted-foreground font-semibold flex flex-wrap items-center gap-2 mt-0.5">
                <span>🚘 {driver?.vehicleModel || "Registered Cab"} ({driver?.vehicleNumber || "Assigned"})</span>
                <span>•</span>
                <span className="text-amber-500 font-bold">⭐ {driver?.rating || "4.9"}</span>
                <span>•</span>
                <span>{driver?.totalTrips || 0} Trips</span>
              </p>
            </div>
          </div>

          <div className="flex items-center gap-2">
            <span
              className={`text-xs font-black px-3 py-1.5 rounded-xl uppercase tracking-wider ${
                driver?.documentsApproved
                  ? "bg-green-500/10 text-green-600 border border-green-500/20"
                  : isRejected
                  ? "bg-destructive/10 text-destructive border border-destructive/20"
                  : "bg-amber-500/10 text-amber-600 border border-amber-500/20"
              }`}
            >
              {driver?.documentsApproved
                ? "Verified Partner ✅"
                : isRejected
                ? "Resubmission Needed ❌"
                : "Review Pending ⏳"}
            </span>

            <Link
              to="/driver/onboarding"
              className="px-3 py-1.5 rounded-xl border border-border text-xs font-bold text-muted-foreground hover:text-foreground"
            >
              Edit KYC
            </Link>
          </div>
        </div>

        {/* Live GPS Broadcasting Card */}
        <div
          className={`rounded-2xl p-3.5 border flex flex-col sm:flex-row sm:items-center justify-between gap-3 ${
            gpsEnabled && gpsState.tracking
              ? "bg-green-500/10 border-green-500/30"
              : "bg-card border-border"
          }`}
        >
          <div className="flex items-start gap-2.5">
            <div
              className={`w-8 h-8 rounded-xl flex items-center justify-center shrink-0 ${
                gpsEnabled && gpsState.tracking
                  ? "bg-green-600 text-white"
                  : "bg-muted text-muted-foreground"
              }`}
            >
              <Navigation className="w-4 h-4" />
            </div>
            <div>
              <p className="text-xs font-black text-foreground">
                {gpsEnabled && gpsState.tracking
                  ? "Live GPS Sharing ON (Visible to Dispatch Admin)"
                  : gpsEnabled
                  ? "Waiting for Browser GPS Permission..."
                  : "Live GPS Sharing OFF"}
              </p>
              <p className="text-[11px] text-muted-foreground font-semibold">
                {gpsState.error
                  ? gpsState.error
                  : gpsState.lat != null
                  ? `Coords: ${gpsState.lat.toFixed(4)}, ${gpsState.lng.toFixed(4)} • Last ping ${gpsState.lastAt}`
                  : "Updates automatically every 15s while Driver Portal stays open"}
              </p>
            </div>
          </div>

          <button
            type="button"
            onClick={handleToggleGps}
            className={`px-3.5 py-2 rounded-xl text-xs font-black transition-colors shrink-0 ${
              gpsEnabled
                ? "bg-green-600 hover:bg-green-700 text-white"
                : "bg-muted hover:bg-muted/80 text-foreground border border-border"
            }`}
          >
            {gpsEnabled ? "Online • Pause GPS" : "Go Online (Share GPS)"}
          </button>
        </div>

        {/* Rejected KYC Warning */}
        {isRejected && (
          <div className="bg-destructive/10 border border-destructive/25 rounded-2xl p-4 text-xs space-y-1.5">
            <p className="font-black text-destructive flex items-center gap-1.5">
              <AlertCircle className="w-4 h-4" />
              <span>Application Returned for Resubmission</span>
            </p>
            <p className="text-foreground font-semibold">
              Dispatch Notes: {driver?.adminNotes || "Please review and update your uploaded vehicle/DL documents."}
            </p>
            <Link
              to="/driver/onboarding"
              className="inline-flex items-center gap-1 font-black text-primary hover:underline pt-1"
            >
              <span>Update KYC & Resubmit ➔</span>
            </Link>
          </div>
        )}

        {/* Verification Status Warning if Pending Approval */}
        {!isEligible && !isRejected && (
          <div className="bg-amber-500/10 border border-amber-500/25 rounded-2xl p-4 text-xs space-y-1">
            <p className="font-black text-amber-700 dark:text-amber-400 flex items-center gap-1.5">
              <AlertCircle className="w-4 h-4" />
              <span>Application Under Admin Review</span>
            </p>
            <p className="text-muted-foreground font-medium leading-relaxed">
              Your licence and vehicle documents are currently being checked by the Pondy Tours dispatch desk. Duties will appear once approved.
            </p>
          </div>
        )}

        {/* Duties Section Header & Filter Tabs */}
        <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2 pt-2">
          <div>
            <h3 className="text-sm font-black uppercase text-foreground tracking-wider">
              Assigned Trip Duties ({duties.length})
            </h3>
            <p className="text-[11px] text-muted-foreground">
              Start trips with Base Fare + Driver Allowance, and add Toll/Other charges at trip close
            </p>
          </div>

          <div className="flex items-center gap-1.5 text-xs font-bold">
            {[
              { id: "active", label: `Active (${duties.filter((d) => d.status !== "completed").length})` },
              { id: "completed", label: `Closed (${duties.filter((d) => d.status === "completed").length})` },
              { id: "all", label: `All (${duties.length})` },
            ].map((tab) => (
              <button
                key={tab.id}
                onClick={() => setDutyFilter(tab.id)}
                className={`px-3 py-1.5 rounded-xl transition-colors ${
                  dutyFilter === tab.id
                    ? "bg-primary text-primary-foreground font-black shadow-sm"
                    : "bg-card border border-border text-muted-foreground hover:text-foreground"
                }`}
              >
                {tab.label}
              </button>
            ))}
          </div>
        </div>

        {/* Duties Cards */}
        {filteredDuties.length === 0 ? (
          <div className="bg-card border border-border rounded-2xl p-10 text-center space-y-2">
            <Car className="w-8 h-8 text-muted-foreground mx-auto" />
            <p className="text-sm font-black text-foreground">
              {duties.length === 0 ? "No Active Trips Assigned" : "No duties in this tab"}
            </p>
            <p className="text-xs text-muted-foreground max-w-sm mx-auto">
              {isEligible
                ? "When dispatch assigns a trip to your mobile number, it will appear here."
                : "Duties will be visible here once your documents are approved by the dispatch desk."}
            </p>
          </div>
        ) : (
          <div className="grid md:grid-cols-2 gap-4">
            {filteredDuties.map((duty) => {
              const baseFare = roundInr(duty.baseFare ?? 0);
              const allowance = roundInr(duty.driverAllowance ?? 0);
              const toll = roundInr(duty.tollCharges ?? 0);
              const other = roundInr(duty.otherCharges ?? 0);
              const advance = roundInr(duty.advancePaid ?? 0);
              const total = roundInr(duty.actualFare ?? baseFare + allowance + toll + other);
              const balance = roundInr(duty.balanceAmount ?? Math.max(0, total - advance));
              const waPhone = cleanPhoneForWhatsApp(duty.customerPhone);

              return (
                <div
                  key={duty.id}
                  className="bg-card border border-border rounded-2xl p-4 sm:p-5 shadow-sm space-y-3 flex flex-col justify-between"
                >
                  <div className="space-y-2.5">
                    {/* Header */}
                    <div className="flex items-center justify-between gap-2">
                      <div className="flex items-center gap-1.5">
                        <span className="text-xs font-black text-primary bg-primary/10 px-2.5 py-1 rounded-lg">
                          #{duty.bookingId}
                        </span>
                        <span
                          className={`text-[10px] font-black uppercase px-2 py-0.5 rounded-full ${
                            duty.tripType === "round"
                              ? "bg-purple-500/10 text-purple-600 border border-purple-500/20"
                              : "bg-blue-500/10 text-blue-600 border border-blue-500/20"
                          }`}
                        >
                          {duty.tripType === "round" ? "Round Trip" : "One-Way"}
                        </span>
                      </div>

                      <span
                        className={`text-[10px] font-black uppercase px-2 py-0.5 rounded-full border ${
                          duty.status === "completed"
                            ? "bg-green-500/10 text-green-600 border-green-500/20"
                            : duty.status === "in_progress"
                            ? "bg-indigo-500/10 text-indigo-600 border-indigo-500/20"
                            : "bg-amber-500/10 text-amber-600 border-amber-500/20"
                        }`}
                      >
                        {duty.status.replace("_", " ")}
                      </span>
                    </div>

                    {/* Customer Info */}
                    <div className="flex items-baseline justify-between pb-1.5 border-b border-border">
                      <div>
                        <span className="text-[10px] text-muted-foreground uppercase font-bold block">Passenger</span>
                        <h4 className="font-black text-base text-foreground">{duty.customerName}</h4>
                      </div>
                      <div className="flex items-center gap-1.5">
                        <a
                          href={`tel:${duty.customerPhone}`}
                          className="p-2 rounded-xl bg-primary text-primary-foreground text-xs font-bold flex items-center gap-1"
                          title="Call Customer"
                        >
                          <Phone className="w-3.5 h-3.5" />
                          <span>Call</span>
                        </a>
                        {waPhone && (
                          <a
                            href={`https://api.whatsapp.com/send?phone=${waPhone}&text=${encodeURIComponent(
                              `Hello ${duty.customerName}, I am ${driver?.name}, your Pondy Tours driver for trip #${duty.bookingId} (${duty.pickup} to ${duty.drop}).`
                            )}`}
                            target="_blank"
                            rel="noreferrer"
                            className="p-2 rounded-xl bg-green-600 text-white"
                            title="WhatsApp Customer"
                          >
                            <MessageCircle className="w-3.5 h-3.5" />
                          </a>
                        )}
                      </div>
                    </div>

                    {/* Route & Schedule */}
                    <div className="py-2.5 px-3 bg-muted/60 rounded-xl text-xs space-y-1.5 border border-border/50">
                      <div className="flex items-center gap-1.5 font-black text-foreground">
                        <MapPin className="w-3.5 h-3.5 text-primary shrink-0" />
                        <span className="truncate">{duty.pickup}</span>
                        <span className="text-primary font-black">➔</span>
                        <span className="truncate">{duty.drop}</span>
                      </div>
                      {duty.optionalStops && (
                        <p className="text-[11px] text-muted-foreground font-semibold pl-5">
                          Via Stops: <span className="text-foreground">{duty.optionalStops}</span>
                        </p>
                      )}
                      <div className="flex items-center justify-between text-[11px] text-muted-foreground font-semibold">
                        <span className="flex items-center gap-1">
                          <Calendar className="w-3 h-3 text-primary" />
                          <span>{duty.travelDate} at {duty.preferredTime}</span>
                        </span>
                        <span className="uppercase font-bold text-foreground bg-background px-1.5 py-0.5 rounded border border-border">
                          {duty.vehicleType}
                        </span>
                      </div>
                      {duty.returnDate && (
                        <p className="text-[11px] text-purple-600 dark:text-purple-400 font-bold">
                          🔄 Return: {duty.returnDate} at {duty.returnTime || "Flexible"}
                        </p>
                      )}
                      {(duty.passengerCount > 1 || duty.luggageInfo) && (
                        <div className="flex flex-wrap gap-3 text-[10px] text-muted-foreground font-semibold pt-0.5">
                          {duty.passengerCount > 1 && (
                            <span className="flex items-center gap-1">
                              <Users className="w-3 h-3" /> {duty.passengerCount} Passengers
                            </span>
                          )}
                          {duty.luggageInfo && (
                            <span className="flex items-center gap-1">
                              <Luggage className="w-3 h-3" /> {duty.luggageInfo}
                            </span>
                          )}
                        </div>
                      )}
                      {duty.adminNotes && (
                        <p className="text-[11px] text-amber-600 dark:text-amber-400 font-bold pt-1 border-t border-border/40">
                          📝 Note: {duty.adminNotes}
                        </p>
                      )}
                    </div>

                    {/* Itemized Billing Summary */}
                    <div className="p-3 rounded-xl bg-primary/5 border border-primary/15 space-y-1.5 text-xs">
                      <div className="flex justify-between text-[11px]">
                        <span className="text-muted-foreground font-semibold">Base Trip Fare:</span>
                        <span className="font-bold text-foreground">{formatInr(baseFare)}</span>
                      </div>
                      <div className="flex justify-between text-[11px]">
                        <span className="text-muted-foreground font-semibold">Driver Allowance (Bata):</span>
                        <span className="font-bold text-foreground">{formatInr(allowance)}</span>
                      </div>
                      {(toll > 0 || duty.status === "completed") && (
                        <div className="flex justify-between text-[11px]">
                          <span className="text-muted-foreground font-semibold">Toll Charges:</span>
                          <span className="font-bold text-foreground">{formatInr(toll)}</span>
                        </div>
                      )}
                      {(other > 0 || duty.status === "completed") && (
                        <div className="flex justify-between text-[11px]">
                          <span className="text-muted-foreground font-semibold">
                            Other Charges{duty.otherChargesNote ? ` (${duty.otherChargesNote})` : ""}:
                          </span>
                          <span className="font-bold text-foreground">{formatInr(other)}</span>
                        </div>
                      )}
                      {advance > 0 && (
                        <div className="flex justify-between text-[11px] text-green-600">
                          <span className="font-semibold">Advance Paid:</span>
                          <span className="font-bold">- {formatInr(advance)}</span>
                        </div>
                      )}

                      <div className="flex items-center justify-between pt-2 border-t border-primary/15">
                        <div>
                          <span className="text-[10px] text-muted-foreground uppercase font-bold block">Total Fare</span>
                          <span className="font-black text-foreground text-sm">{formatInr(total)}</span>
                        </div>
                        <div className="text-right">
                          <span className="text-[10px] text-muted-foreground uppercase font-bold block">
                            {duty.status === "completed" ? "Collected / Balance" : "Cash/UPI to Collect"}
                          </span>
                          <span className="text-base font-black text-primary">{formatInr(balance)}</span>
                        </div>
                      </div>
                    </div>
                  </div>

                  {/* Duty Status Action */}
                  <div className="pt-2">
                    {duty.status === "in_progress" ? (
                      <button
                        onClick={() => handleOpenCloseModal(duty)}
                        className="w-full py-2.5 rounded-xl bg-green-600 hover:bg-green-700 text-white font-black text-xs flex items-center justify-center gap-1.5 shadow-md shadow-green-600/20"
                      >
                        <Receipt className="w-4 h-4" />
                        <span>Close Trip & Add Toll / Other</span>
                      </button>
                    ) : duty.status === "completed" ? (
                      <div className="w-full py-2 rounded-xl bg-green-500/10 text-green-600 font-bold text-xs text-center">
                        ✓ Trip Closed & Settled ({formatInr(total)})
                      </div>
                    ) : (
                      <button
                        onClick={() => handleOpenStartModal(duty)}
                        className="w-full py-2.5 rounded-xl bg-primary hover:bg-primary/95 text-primary-foreground font-black text-xs flex items-center justify-center gap-1.5 shadow-md"
                      >
                        <Play className="w-3.5 h-3.5" />
                        <span>Start Trip (Fare + Allowance)</span>
                      </button>
                    )}
                  </div>
                </div>
              );
            })}
          </div>
        )}
      </main>

      {/* ============================================================== */}
      {/* MODAL 1: START TRIP WITH FARE + DRIVER ALLOWANCE               */}
      {/* ============================================================== */}
      {startingDuty && (
        <div className="fixed inset-0 z-50 bg-black/60 backdrop-blur-sm flex items-center justify-center p-3 sm:p-4">
          <div className="bg-card border border-border rounded-3xl p-5 sm:p-6 max-w-md w-full shadow-2xl animate-fade-in space-y-4">
            <div className="flex items-center justify-between pb-3 border-b border-border">
              <div>
                <h3 className="text-base font-black text-foreground">
                  Start Journey: #{startingDuty.bookingId}
                </h3>
                <p className="text-xs text-muted-foreground font-semibold">
                  {startingDuty.pickup} ➔ {startingDuty.drop}
                </p>
              </div>
              <button
                type="button"
                onClick={() => setStartingDuty(null)}
                className="p-1.5 text-muted-foreground hover:text-foreground rounded-lg"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <form onSubmit={handleConfirmStartTrip} className="space-y-3.5">
              <p className="text-xs text-muted-foreground">
                Confirm the starting Base Fare and Driver Allowance before beginning the trip. Toll and Other charges will be added when closing the trip.
              </p>

              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label className="block text-[11px] font-black uppercase text-muted-foreground mb-1">
                    Base Fare (₹)
                  </label>
                  <input
                    type="number"
                    min="0"
                    value={startBaseFare}
                    onChange={(e) => setStartBaseFare(roundInr(e.target.value))}
                    className="w-full px-3 py-2 bg-background border border-border rounded-xl text-sm font-bold text-foreground"
                  />
                </div>
                <div>
                  <label className="block text-[11px] font-black uppercase text-muted-foreground mb-1">
                    Driver Allowance (₹)
                  </label>
                  <input
                    type="number"
                    min="0"
                    value={startAllowance}
                    onChange={(e) => setStartAllowance(roundInr(e.target.value))}
                    className="w-full px-3 py-2 bg-background border border-border rounded-xl text-sm font-bold text-foreground"
                  />
                </div>
              </div>

              <div className="p-3 rounded-2xl bg-primary/5 border border-primary/20 flex items-center justify-between text-xs">
                <span className="font-bold text-muted-foreground">Starting Trip Total:</span>
                <span className="text-lg font-black text-primary">
                  {formatInr(roundInr(startBaseFare) + roundInr(startAllowance))}
                </span>
              </div>

              <div className="flex gap-2 pt-1">
                <button
                  type="button"
                  onClick={() => setStartingDuty(null)}
                  className="w-1/3 py-2.5 rounded-xl border border-border text-foreground font-bold text-xs hover:bg-muted"
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  disabled={submittingStart}
                  className="w-2/3 py-2.5 rounded-xl bg-primary hover:bg-primary/95 text-primary-foreground font-black text-xs flex items-center justify-center gap-1.5 shadow"
                >
                  <Play className="w-3.5 h-3.5" />
                  <span>{submittingStart ? "Starting..." : "Confirm & Start Trip"}</span>
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* ============================================================== */}
      {/* MODAL 2: CLOSE TRIP SETTLEMENT (TOLL + OTHER CHARGES)          */}
      {/* ============================================================== */}
      {closingDuty && (
        <div className="fixed inset-0 z-50 bg-black/60 backdrop-blur-sm flex items-center justify-center p-3 sm:p-4">
          <div className="bg-card border border-border rounded-3xl p-5 sm:p-6 max-w-md w-full shadow-2xl animate-fade-in max-h-[90vh] overflow-y-auto space-y-4">
            <div className="flex items-center justify-between pb-3 border-b border-border">
              <div>
                <h3 className="text-base font-black text-foreground">
                  Close Trip Settlement: #{closingDuty.bookingId}
                </h3>
                <p className="text-xs text-muted-foreground font-semibold">
                  {closingDuty.customerName} • {closingDuty.pickup} ➔ {closingDuty.drop}
                </p>
              </div>
              <button
                type="button"
                onClick={() => setClosingDuty(null)}
                className="p-1.5 text-muted-foreground hover:text-foreground rounded-lg"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <form onSubmit={handleConfirmCloseTrip} className="space-y-3.5">
              {/* Starting Charges Summary */}
              <div className="p-3 bg-muted/60 rounded-2xl border border-border text-xs space-y-1.5">
                <div className="flex justify-between">
                  <span className="text-muted-foreground font-semibold">Base Trip Fare:</span>
                  <span className="font-bold text-foreground">{formatInr(closeBase)}</span>
                </div>
                <div className="flex justify-between">
                  <span className="text-muted-foreground font-semibold">Driver Allowance (Bata):</span>
                  <span className="font-bold text-foreground">{formatInr(closeAllowance)}</span>
                </div>
                {closeAdvance > 0 && (
                  <div className="flex justify-between text-green-600">
                    <span className="font-semibold">Advance Already Paid:</span>
                    <span className="font-bold">- {formatInr(closeAdvance)}</span>
                  </div>
                )}
              </div>

              {/* Toll & Other Charges Inputs */}
              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label className="block text-[11px] font-black uppercase text-muted-foreground mb-1">
                    Toll Charges (₹)
                  </label>
                  <input
                    type="number"
                    min="0"
                    placeholder="0"
                    value={tollCharges}
                    onChange={(e) => setTollCharges(e.target.value)}
                    className="w-full px-3 py-2.5 bg-background border border-border rounded-xl text-sm font-bold text-foreground"
                  />
                </div>
                <div>
                  <label className="block text-[11px] font-black uppercase text-muted-foreground mb-1">
                    Other Charges (₹)
                  </label>
                  <input
                    type="number"
                    min="0"
                    placeholder="0"
                    value={otherCharges}
                    onChange={(e) => setOtherCharges(e.target.value)}
                    className="w-full px-3 py-2.5 bg-background border border-border rounded-xl text-sm font-bold text-foreground"
                  />
                </div>
              </div>

              <div>
                <label className="block text-[11px] font-black uppercase text-muted-foreground mb-1">
                  Other Charges Details (Optional)
                </label>
                <input
                  type="text"
                  placeholder="E.g. Parking fee, State border permit, Hill charge, Extra km/wait..."
                  value={otherChargesNote}
                  onChange={(e) => setOtherChargesNote(e.target.value)}
                  className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-semibold text-foreground"
                />
              </div>

              {/* Live Final Calculation Box */}
              <div className="p-3.5 rounded-2xl bg-green-500/10 border border-green-500/25 space-y-1.5 text-xs">
                <div className="flex justify-between">
                  <span className="font-bold text-muted-foreground">Final Total Fare:</span>
                  <span className="font-black text-foreground text-sm">{formatInr(closeFinalTotal)}</span>
                </div>
                <div className="flex justify-between items-center pt-1 border-t border-green-500/20">
                  <span className="font-black uppercase text-green-700 dark:text-green-400">
                    Cash/UPI to Collect:
                  </span>
                  <span className="font-black text-lg text-green-700 dark:text-green-400">
                    {formatInr(closeBalance)}
                  </span>
                </div>
              </div>

              <div className="flex gap-2 pt-1">
                <button
                  type="button"
                  onClick={() => setClosingDuty(null)}
                  className="w-1/3 py-2.5 rounded-xl border border-border text-foreground font-bold text-xs hover:bg-muted"
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  disabled={submittingClose}
                  className="w-2/3 py-2.5 rounded-xl bg-green-600 hover:bg-green-700 text-white font-black text-xs flex items-center justify-center gap-1.5 shadow-md"
                >
                  <CheckCircle2 className="w-4 h-4" />
                  <span>{submittingClose ? "Closing Trip..." : "Complete & Close Trip"}</span>
                </button>
              </div>
            </form>
          </div>
        </div>
      )}
    </div>
  );
}
