import React, { useState, useEffect, useCallback } from "react";
import { useNavigate, Link } from "react-router-dom";
import {
  isAdminLoggedIn,
  getAdminUser,
  clearAdminSession,
  fetchAdminStats,
  fetchAdminLeads,
  updateLeadStatus,
  fetchAdminBookings,
  updateBookingDetails,
  fetchAdminPricing,
  saveAdminPricing,
  trackAnalyticsEvent,
  convertLeadToBooking,
  fetchAdminDrivers,
  createAdminDriver,
  updateAdminDriver,
  deleteAdminDriver,
  runAdminDriverAiVerify,
  fetchAdminSettings,
  updateAdminSettings,
  fetchAdminVehicles,
  fetchAdminFleetData,
  createAdminVehicle,
  updateAdminVehicle,
  deleteAdminVehicle,
  fetchAdminReports,
  downloadAdminReportsCsv,
  parsePartnerRideText,
  importPartnerBookings,
  fetchAdminCustomers,
  resetAdminCustomerPassword,
  adminActAsDriver,
  setDriverSession,
  submitBookingCorrection,
  fetchAdminDriverKycDocuments,
  fetchAdminActivityLogs,
} from "../../api";
import { toast } from "sonner";
import { AdminLiveFleetMapTab } from "../../components/LiveFleetMap";
import NotificationBell from "../../components/NotificationBell";
import {
  ShieldCheck,
  Users,
  MessageCircle,
  TrendingUp,
  Car,
  Search,
  Filter,
  RefreshCw,
  Phone,
  Calendar,
  Clock,
  ArrowRight,
  LogOut,
  ExternalLink,
  Edit3,
  CheckCircle2,
  AlertCircle,
  X,
  Save,
  IndianRupee,
  UserCheck,
  Plus,
  Trash2,
  FileCheck,
  Award,
  BarChart3,
  Check,
  Star,
  MapPin,
  FileText,
  User,
  Layers,
  ChevronRight,
  TrendingDown,
  Activity,
  CheckCircle,
  Clock3,
  Sparkles,
  Camera,
  AlertTriangle,
  Settings,
  KeyRound,
  Eye,
  EyeOff,
  Download,
  Upload,
  ClipboardPaste,
  Wallet,
} from "lucide-react";

// Helpers for numeric rounding & WhatsApp formatting
const roundVal = (val) => Math.round(Number(val) || 0);
const formatInr = (val) => `₹${roundVal(val).toLocaleString("en-IN")}`;

const SOURCE_OPTIONS = [
  { value: "all", label: "All Sources" },
  { value: "website", label: "Website" },
  { value: "makemytrip", label: "MakeMyTrip" },
  { value: "goibibo", label: "Goibibo" },
  { value: "savaari", label: "Savaari" },
  { value: "cabbazar", label: "CabBazar" },
  { value: "b2b_agent", label: "B2B Agent" },
  { value: "phone_whatsapp", label: "Phone / WA" },
];

const getSourceBadgeMeta = (src) => {
  switch ((src || "website").toLowerCase()) {
    case "makemytrip":
      return { label: "MakeMyTrip", cls: "bg-red-500/10 text-red-600 border border-red-500/20" };
    case "goibibo":
      return { label: "Goibibo", cls: "bg-orange-500/10 text-orange-600 border border-orange-500/20" };
    case "savaari":
      return { label: "Savaari", cls: "bg-sky-500/10 text-sky-600 border border-sky-500/20" };
    case "cabbazar":
      return { label: "CabBazar", cls: "bg-teal-500/10 text-teal-600 border border-teal-500/20" };
    case "b2b_agent":
      return { label: "B2B Agent", cls: "bg-indigo-500/10 text-indigo-600 border border-indigo-500/20" };
    case "phone_whatsapp":
      return { label: "Phone / WA", cls: "bg-emerald-500/10 text-emerald-600 border border-emerald-500/20" };
    default:
      return { label: "Website", cls: "bg-muted text-muted-foreground border border-border" };
  }
};

const parseCsvTextToRides = (csvText) => {
  const lines = String(csvText || "")
    .replace(/^\uFEFF/, "")
    .split(/\r?\n/)
    .map((l) => l.trim())
    .filter(Boolean);
  if (lines.length < 2) return [];

  const splitLine = (line) => {
    const out = [];
    let cur = "";
    let inQuotes = false;
    for (let i = 0; i < line.length; i++) {
      const ch = line[i];
      if (ch === '"') {
        if (inQuotes && line[i + 1] === '"') {
          cur += '"';
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch === "," && !inQuotes) {
        out.push(cur.trim());
        cur = "";
      } else {
        cur += ch;
      }
    }
    out.push(cur.trim());
    return out;
  };

  const headers = splitLine(lines[0]).map((h) => h.toLowerCase().replace(/[^a-z0-9]/g, ""));
  const findCol = (aliases) => {
    for (const a of aliases) {
      const idx = headers.findIndex((h) => h === a || h.includes(a));
      if (idx !== -1) return idx;
    }
    return -1;
  };

  const colMap = {
    source: findCol(["source", "platform", "channel"]),
    externalBookingRef: findCol(["ref", "bookingref", "externalref", "partnerref", "pnr"]),
    customerName: findCol(["customername", "guestname", "customer", "guest", "name"]),
    customerPhone: findCol(["customerphone", "phone", "mobile", "contact"]),
    pickup: findCol(["pickup", "from", "origin"]),
    drop: findCol(["drop", "to", "destination"]),
    travelDate: findCol(["traveldate", "date", "pickupdate"]),
    preferredTime: findCol(["preferredtime", "time", "pickuptime"]),
    tripType: findCol(["triptype", "type"]),
    vehicleType: findCol(["vehicletype", "vehicle", "cabcategory", "category"]),
    baseFare: findCol(["basefare", "fare", "amount"]),
    driverAllowance: findCol(["driverallowance", "allowance", "bata"]),
    tollCharges: findCol(["tollcharges", "toll"]),
    otherCharges: findCol(["othercharges", "other"]),
    partnerCommission: findCol(["partnercommission", "commission"]),
    advancePaid: findCol(["advancepaid", "advance"]),
  };

  const rows = [];
  for (let i = 1; i < lines.length; i++) {
    const cells = splitLine(lines[i]);
    const getVal = (key, fallback = "") => {
      const idx = colMap[key];
      return idx !== -1 && cells[idx] !== undefined ? cells[idx] : fallback;
    };
    const pickup = getVal("pickup");
    const drop = getVal("drop");
    if (!pickup || !drop) continue;
    rows.push({
      source: (getVal("source", "b2b_agent") || "b2b_agent").toLowerCase().replace(/\s+/g, "_"),
      externalBookingRef: getVal("externalBookingRef"),
      customerName: getVal("customerName", "Partner Guest") || "Partner Guest",
      customerPhone: getVal("customerPhone", "0000000000") || "0000000000",
      pickup,
      drop,
      travelDate: getVal("travelDate") || new Date().toISOString().slice(0, 10),
      preferredTime: getVal("preferredTime", "06:00 AM") || "06:00 AM",
      tripType: getVal("tripType", "oneway") || "oneway",
      vehicleType: (getVal("vehicleType", "sedan") || "sedan").toLowerCase(),
      baseFare: roundVal(getVal("baseFare", 0)),
      driverAllowance: roundVal(getVal("driverAllowance", 0)),
      tollCharges: roundVal(getVal("tollCharges", 0)),
      otherCharges: roundVal(getVal("otherCharges", 0)),
      partnerCommission: roundVal(getVal("partnerCommission", 0)),
      advancePaid: roundVal(getVal("advancePaid", 0)),
    });
  }
  return rows;
};

const cleanPhoneForWhatsApp = (phone) => {
  if (!phone) return "";
  let digits = String(phone).replace(/[^0-9]/g, "");
  if (digits.length === 11 && digits.startsWith("0")) {
    digits = digits.slice(1);
  }
  if (digits.length === 10) {
    digits = "91" + digits;
  }
  return digits;
};

export default function AdminDashboard() {
  const navigate = useNavigate();
  const [currentUser, setCurrentUser] = useState(null);
  
  // Navigation Tabs: 'leads' | 'bookings' | 'drivers' | 'vehicles' | 'pricing' | 'reports'
  const [activeTab, setActiveTab] = useState("leads");

  // 1. Metric Stats (4 Core Cards)
  const [stats, setStats] = useState({
    todayLeads: 0,
    totalLeads: 0,
    newEnquiries: 0,
    pendingBookings: 0,
    activeTrips: 0,
    completedTrips: 0,
    cancelledTrips: 0,
    totalBookings: 0,
    whatsappClicks: 0,
    conversionRate: 0,
    cancellationRate: 0,
  });

  // 2. Leads State
  const [leads, setLeads] = useState([]);
  const [leadStatusFilter, setLeadStatusFilter] = useState("all");
  const [leadSourceFilter, setLeadSourceFilter] = useState("all");
  const [leadSearch, setLeadSearch] = useState("");
  const [loadingLeads, setLoadingLeads] = useState(false);

  // 3. Bookings State
  const [bookings, setBookings] = useState([]);
  const [bookingStatusFilter, setBookingStatusFilter] = useState("all");
  const [bookingTripTypeFilter, setBookingTripTypeFilter] = useState("all"); // 'all' | 'oneway' | 'round'
  const [bookingSourceFilter, setBookingSourceFilter] = useState("all");
  const [bookingSearch, setBookingSearch] = useState("");
  const [loadingBookings, setLoadingBookings] = useState(false);

  // Edit / Driver Assignment Modal
  const [editingBooking, setEditingBooking] = useState(null);
  const [savingBooking, setSavingBooking] = useState(false);

  // 3B. Partner & Aggregator Ride Import State
  const [partnerModalOpen, setPartnerModalOpen] = useState(false);
  const [partnerImportMode, setPartnerImportMode] = useState("paste"); // 'paste' | 'manual' | 'csv'
  const [partnerRawText, setPartnerRawText] = useState("");
  const [parsingPartnerText, setParsingPartnerText] = useState(false);
  const [importingPartner, setImportingPartner] = useState(false);
  const [partnerCsvRows, setPartnerCsvRows] = useState([]);
  const [partnerForm, setPartnerForm] = useState({
    source: "makemytrip",
    externalBookingRef: "",
    customerName: "",
    customerPhone: "",
    pickup: "",
    drop: "",
    travelDate: new Date().toISOString().slice(0, 10),
    preferredTime: "06:00 AM",
    tripType: "oneway",
    vehicleType: "sedan",
    baseFare: 0,
    driverAllowance: 400,
    tollCharges: 0,
    otherCharges: 0,
    partnerCommission: 0,
    advancePaid: 0,
    driverName: "",
    driverPhone: "",
    vehicleNumber: "",
    adminNotes: "",
  });

  // 4. Drivers State
  const [drivers, setDrivers] = useState([]);
  const [loadingDrivers, setLoadingDrivers] = useState(false);
  const [driverSearch, setDriverSearch] = useState("");
  const [driverStatusFilter, setDriverStatusFilter] = useState("all");
  const [driverModalOpen, setDriverModalOpen] = useState(false);
  const [editingDriver, setEditingDriver] = useState(null);
  const [showDriverPassword, setShowDriverPassword] = useState(false);
  const [savingDriver, setSavingDriver] = useState(false);
  const [reviewingDriver, setReviewingDriver] = useState(null);
  const [reviewNotes, setReviewNotes] = useState("");
  const [savingReview, setSavingReview] = useState(false);
  const [runningAiVerify, setRunningAiVerify] = useState(false);
  const [loadingKycDocs, setLoadingKycDocs] = useState(false);
  const [bookingDateFilter, setBookingDateFilter] = useState("");
  const [maskPiiCsv, setMaskPiiCsv] = useState(false);
  const [activityLogs, setActivityLogs] = useState([]);
  const [loadingActivityLogs, setLoadingActivityLogs] = useState(false);
  const [correctionMode, setCorrectionMode] = useState(false);
  const [correctionReason, setCorrectionReason] = useState("");
  const [savingCorrection, setSavingCorrection] = useState(false);
  const [newDriver, setNewDriver] = useState({
    name: "",
    phone: "",
    newPassword: "",
    recoveryPin: "",
    city: "Pondicherry",
    emergencyContact: "",
    experienceYears: 1,
    licenseNumber: "",
    licenseExpiry: "",
    aadhaarNumber: "",
    vehicleCategory: "sedan",
    vehicleModel: "",
    vehicleNumber: "",
    rcNumber: "",
    insuranceExpiry: "",
    fitnessExpiry: "",
    status: "active",
    documentsApproved: true,
  });

  // 5. Vehicles State
  const [vehicles, setVehicles] = useState([]);
  const [fleetExpirySummary, setFleetExpirySummary] = useState({ expiredCount: 0, expiringSoonCount: 0, compliantCount: 0 });
  const [loadingVehicles, setLoadingVehicles] = useState(false);
  const [vehicleCategoryFilter, setVehicleCategoryFilter] = useState("all");
  const [vehicleModalOpen, setVehicleModalOpen] = useState(false);
  const [editingVehicle, setEditingVehicle] = useState(null);
  const [savingVehicle, setSavingVehicle] = useState(false);
  const [newVehicle, setNewVehicle] = useState({
    category: "sedan",
    modelName: "",
    registrationNumber: "",
    assignedDriverId: "",
    insuranceExpiry: "",
    fitnessExpiry: "",
    rcExpiry: "",
    permitExpiry: "",
    pucExpiry: "",
    status: "active",
  });

  // 6. Pricing State
  const [pricingList, setPricingList] = useState([]);
  const [loadingPricing, setLoadingPricing] = useState(false);
  const [savingPricing, setSavingPricing] = useState(false);

  // 7. Reports State
  const [reportsData, setReportsData] = useState(null);
  const [loadingReports, setLoadingReports] = useState(false);
  const [reportStartDate, setReportStartDate] = useState("");
  const [reportEndDate, setReportEndDate] = useState("");
  const [reportSourceFilter, setReportSourceFilter] = useState("all");
  const [reportDatePreset, setReportDatePreset] = useState("all");
  const [exportingCsv, setExportingCsv] = useState("");

  // 8. Admin AI & Settings State
  const [aiSettings, setAiSettings] = useState({
    hasNvidiaApiKey: false,
    nvidiaApiKeyMasked: "",
    nvidiaVisionModel: "meta/llama-3.2-11b-vision-instruct",
    contactPhone: "+91 63740 70342",
    contactWhatsapp: "+91 63740 70342",
    officeAddress: "",
  });
  const [nvidiaApiKeyInput, setNvidiaApiKeyInput] = useState("");
  const [showApiKeyInput, setShowApiKeyInput] = useState(false);
  const [savingSettings, setSavingSettings] = useState(false);
  const [previewDoc, setPreviewDoc] = useState(null); // { label, url }
  const [customerAccounts, setCustomerAccounts] = useState([]);
  const [customerQuery, setCustomerQuery] = useState("");
  const [loadingCustomers, setLoadingCustomers] = useState(false);

  const handleSearchCustomers = useCallback(async (q = "") => {
    setLoadingCustomers(true);
    const list = await fetchAdminCustomers(q);
    setCustomerAccounts(Array.isArray(list) ? list : Array.isArray(list?.customers) ? list.customers : []);
    setLoadingCustomers(false);
  }, []);

  const handleResetCustomerPw = async (cust) => {
    const newPw = window.prompt(
      `Enter a new temporary password (min 4 chars) for ${cust.name} (${cust.phone}):`,
      "Pondy@123"
    );
    if (!newPw || newPw.trim().length < 4) {
      if (newPw !== null) toast.error("Password must be at least 4 characters.");
      return;
    }
    const res = await resetAdminCustomerPassword(cust.id, newPw.trim());
    if (res?.success) {
      toast.success(res.message || `Password updated for ${cust.name}`);
    } else {
      toast.error(res?.error || "Failed to update password");
    }
  };

  // Auth Guard
  useEffect(() => {
    if (!isAdminLoggedIn()) {
      navigate("/admin/login");
      return;
    }
    setCurrentUser(getAdminUser());
  }, [navigate]);

  // Load Dashboard Data Handlers
  const loadStats = useCallback(async () => {
    const data = await fetchAdminStats();
    if (data) setStats(data);
  }, []);

  const loadLeads = useCallback(async () => {
    setLoadingLeads(true);
    const data = await fetchAdminLeads(leadStatusFilter, leadSearch, leadSourceFilter);
    setLeads(Array.isArray(data) ? data : []);
    setLoadingLeads(false);
  }, [leadStatusFilter, leadSearch, leadSourceFilter]);

  const loadBookings = useCallback(async () => {
    setLoadingBookings(true);
    const data = await fetchAdminBookings(bookingStatusFilter, bookingSourceFilter, bookingDateFilter);
    const sanitized = (Array.isArray(data) ? data : []).map((b) => {
      const base = roundVal(b.baseFare ?? b.actualFare ?? b.estimatedFare ?? 0);
      const allowance = roundVal(b.driverAllowance ?? 0);
      const toll = roundVal(b.tollCharges ?? 0);
      const other = roundVal(b.otherCharges ?? 0);
      const fare = b.baseFare !== undefined ? base + allowance + toll + other : roundVal(b.actualFare ?? b.estimatedFare ?? 0);
      const adv = roundVal(b.advancePaid ?? 0);
      const bal = roundVal(b.balanceAmount ?? Math.max(0, fare - adv));
      return {
        ...b,
        baseFare: base,
        driverAllowance: allowance,
        tollCharges: toll,
        otherCharges: other,
        otherChargesNote: b.otherChargesNote || "",
        actualFare: fare,
        estimatedFare: roundVal(b.estimatedFare ?? 0),
        advancePaid: adv,
        balanceAmount: bal,
      };
    });
    setBookings(sanitized);
    setLoadingBookings(false);
  }, [bookingStatusFilter, bookingSourceFilter, bookingDateFilter]);

  const loadDrivers = useCallback(async () => {
    setLoadingDrivers(true);
    const data = await fetchAdminDrivers();
    setDrivers(data);
    setLoadingDrivers(false);
  }, []);

  const loadVehicles = useCallback(async () => {
    setLoadingVehicles(true);
    const res = await fetchAdminFleetData();
    setVehicles(res.vehicles || []);
    setFleetExpirySummary(res.expirySummary || { expiredCount: 0, expiringSoonCount: 0, compliantCount: 0 });
    setLoadingVehicles(false);
  }, []);

  const loadPricing = useCallback(async () => {
    setLoadingPricing(true);
    const data = await fetchAdminPricing();
    setPricingList(data);
    setLoadingPricing(false);
  }, []);

  const loadReports = useCallback(async (overrideParams = null) => {
    setLoadingReports(true);
    const params = overrideParams || {
      startDate: reportStartDate,
      endDate: reportEndDate,
      source: reportSourceFilter,
    };
    const data = await fetchAdminReports(params);
    if (data) setReportsData(data);
    setLoadingReports(false);
  }, [reportStartDate, reportEndDate, reportSourceFilter]);

  const loadSettings = useCallback(async () => {
    const res = await fetchAdminSettings();
    if (res && res.success) {
      setAiSettings({
        hasNvidiaApiKey: Boolean(res.hasNvidiaApiKey),
        nvidiaApiKeyMasked: res.nvidiaApiKeyMasked || "",
        nvidiaVisionModel: res.nvidiaVisionModel || "meta/llama-3.2-11b-vision-instruct",
        contactPhone: res.contactPhone || "+91 63740 70342",
        contactWhatsapp: res.contactWhatsapp || "+91 63740 70342",
        officeAddress: res.officeAddress || "",
      });
    }
  }, []);

  const loadActivityLogs = useCallback(async () => {
    setLoadingActivityLogs(true);
    const data = await fetchAdminActivityLogs();
    setActivityLogs(Array.isArray(data) ? data : Array.isArray(data?.logs) ? data.logs : []);
    setLoadingActivityLogs(false);
  }, []);

  useEffect(() => {
    if (isAdminLoggedIn()) {
      loadStats();
      if (activeTab === "leads") loadLeads();
      if (activeTab === "bookings") {
        loadBookings();
        loadDrivers();
      }
      if (activeTab === "drivers") {
        loadDrivers();
        loadSettings();
      }
      if (activeTab === "vehicles") {
        loadVehicles();
        loadDrivers();
      }
      if (activeTab === "pricing") loadPricing();
      if (activeTab === "reports") loadReports();
      if (activeTab === "settings") {
        loadSettings();
        loadActivityLogs();
      }
    }
  }, [activeTab, loadStats, loadLeads, loadBookings, loadDrivers, loadVehicles, loadPricing, loadReports, loadSettings, loadActivityLogs]);

  // General Handlers
  const handleLogout = () => {
    clearAdminSession();
    toast.success("Logged out successfully");
    navigate("/admin/login");
  };

  const handleLeadStatusChange = async (leadId, newStatus) => {
    const res = await updateLeadStatus(leadId, newStatus);
    if (res.success) {
      toast.success("Lead status updated");
      setLeads((prev) =>
        prev.map((l) => (l.id === leadId ? { ...l, status: newStatus } : l))
      );
      loadStats();
    } else {
      toast.error(res.error || "Failed to update lead");
    }
  };

  const handleOpenEditModal = (booking) => {
    const baseFare = roundVal(booking.baseFare ?? booking.actualFare ?? booking.estimatedFare ?? 0);
    const driverAllowance = roundVal(booking.driverAllowance ?? 0);
    const tollCharges = roundVal(booking.tollCharges ?? 0);
    const otherCharges = roundVal(booking.otherCharges ?? 0);
    const fare = roundVal(booking.actualFare ?? baseFare + driverAllowance + tollCharges + otherCharges);
    const advance = roundVal(booking.advancePaid ?? 0);
    const balance = Math.max(0, fare - advance);
    setEditingBooking({
      ...booking,
      initialStatus: booking.status,
      baseFare,
      driverAllowance,
      tollCharges,
      otherCharges,
      otherChargesNote: booking.otherChargesNote || "",
      actualFare: fare,
      advancePaid: advance,
      balanceAmount: balance,
    });
  };

  const handleBillingComponentChange = (field, rawVal) => {
    setEditingBooking((prev) => {
      if (!prev) return prev;
      const next = {
        ...prev,
        [field]: field === "otherChargesNote" ? rawVal : roundVal(rawVal),
      };
      if (field !== "otherChargesNote") {
        const base = roundVal(next.baseFare);
        const allow = roundVal(next.driverAllowance);
        const toll = roundVal(next.tollCharges);
        const other = roundVal(next.otherCharges);
        const adv = roundVal(next.advancePaid);
        const total = base + allow + toll + other;
        next.actualFare = total;
        next.balanceAmount = Math.max(0, total - adv);
      }
      return next;
    });
  };

  const handleDriverFieldChange = (field, value) => {
    setEditingBooking((prev) => {
      if (!prev) return prev;
      const updated = { ...prev, [field]: value };
      if (
        (field === "driverName" || field === "driverPhone" || field === "vehicleNumber") &&
        value.trim() !== ""
      ) {
        if (prev.status === "pending" || prev.status === "confirmed") {
          updated.status = "driver_assigned";
        }
      }
      return updated;
    });
  };

  const handleSelectDriverForBooking = (driverId) => {
    const drv = drivers.find((d) => String(d.id) === String(driverId));
    if (drv) {
      setEditingBooking((prev) => ({
        ...prev,
        driverName: drv.name,
        driverPhone: drv.phone,
        vehicleNumber: drv.vehicleNumber || prev.vehicleNumber || "",
        status: (prev.status === "pending" || prev.status === "confirmed" || prev.status === "quotation_sent") ? "driver_assigned" : prev.status,
      }));
    }
  };

  const handleSendDriverWhatsApp = (b) => {
    if (!b?.driverPhone) {
      toast.error("Please enter a Driver Phone number first");
      return;
    }
    const cleanPhone = cleanPhoneForWhatsApp(b.driverPhone);
    if (cleanPhone.length < 10) {
      toast.error("Invalid driver phone number. Please enter a valid 10-digit mobile number.");
      return;
    }

    const baseFare = roundVal(b.baseFare ?? b.actualFare ?? b.estimatedFare ?? 0);
    const allowance = roundVal(b.driverAllowance ?? 0);
    const toll = roundVal(b.tollCharges ?? 0);
    const other = roundVal(b.otherCharges ?? 0);
    const fare = roundVal(b.actualFare ?? baseFare + allowance + toll + other);
    const advance = roundVal(b.advancePaid ?? 0);
    const balance = roundVal(b.balanceAmount ?? Math.max(0, fare - advance));

    const message = 
`🚖 *PONDY TOURS & TRAVELS - DUTY ASSIGNMENT*
━━━━━━━━━━━━━━━━━━━━━━
📋 *Duty / Booking ID:* #${b.bookingId}
👤 *Passenger:* ${b.customerName}
📞 *Passenger Contact:* ${b.customerPhone}

📍 *Pickup Location:* ${b.pickup}
🏁 *Drop Location:* ${b.drop}
📅 *Journey Date:* ${b.travelDate} at ${b.preferredTime}
🚗 *Vehicle Category:* ${(b.vehicleType || "CAB").toUpperCase()}
🚘 *Vehicle Reg No:* ${b.vehicleNumber || "Assigned"}
${b.tripType === "round" ? "🔄 *Trip Mode:* ROUND TRIP\n" : "➡️ *Trip Mode:* ONE-WAY DROP\n"}
💰 *FARE & COLLECTION SUMMARY:*
• Base Fare: ₹${baseFare.toLocaleString("en-IN")}
• Driver Allowance: ₹${allowance.toLocaleString("en-IN")}
${toll > 0 ? `• Toll Charges: ₹${toll.toLocaleString("en-IN")}\n` : ""}${other > 0 ? `• Other Charges${b.otherChargesNote ? ` (${b.otherChargesNote})` : ""}: ₹${other.toLocaleString("en-IN")}\n` : ""}• Total Trip Fare: ₹${fare.toLocaleString("en-IN")}
• Advance Collected: ₹${advance.toLocaleString("en-IN")}
• *Cash/UPI to Collect from Customer:* ₹${balance.toLocaleString("en-IN")}
${b.adminNotes ? `\n📝 *Special Driver Instructions:* ${b.adminNotes}` : ""}
━━━━━━━━━━━━━━━━━━━━━━
*Pondy Tours & Travels Dispatch Desk*
📞 24/7 Helpline: +91 90252 32453
🌐 www.pondytourstravels.co.in`;

    trackAnalyticsEvent("admin_driver_whatsapp_dispatch", "/admin", {
      booking_id: b.bookingId,
      driver_name: b.driverName,
      driver_phone: cleanPhone,
      total_fare: fare,
      balance_amount: balance,
    });

    const url = `https://api.whatsapp.com/send?phone=${cleanPhone}&text=${encodeURIComponent(message)}`;
    window.open(url, "_blank");
    toast.success(`Opening WhatsApp duty slip for driver ${b.driverName || b.driverPhone}`);
  };

  const handleSendCustomerWhatsApp = (b) => {
    if (!b?.customerPhone) {
      toast.error("Customer phone number is missing");
      return;
    }
    const cleanPhone = cleanPhoneForWhatsApp(b.customerPhone);
    const baseFare = roundVal(b.baseFare ?? b.actualFare ?? b.estimatedFare ?? 0);
    const allowance = roundVal(b.driverAllowance ?? 0);
    const toll = roundVal(b.tollCharges ?? 0);
    const other = roundVal(b.otherCharges ?? 0);
    const fare = roundVal(b.actualFare ?? baseFare + allowance + toll + other);
    const advance = roundVal(b.advancePaid ?? 0);
    const balance = roundVal(b.balanceAmount ?? Math.max(0, fare - advance));

    const message =
`🚖 *PONDY TOURS & TRAVELS - TRIP CONFIRMATION*
━━━━━━━━━━━━━━━━━━━━━━
Dear *${b.customerName}*, your trip booking is confirmed!

📋 *Booking ID:* ${b.bookingId}
📍 *Pickup Location:* ${b.pickup}
🏁 *Drop Location:* ${b.drop}
📅 *Date & Time:* ${b.travelDate} at ${b.preferredTime}
🚗 *Vehicle Type:* ${(b.vehicleType || "CAB").toUpperCase()}
${b.tripType === "round" ? "🔄 *Trip Mode:* Round Trip\n" : "➡️ *Trip Mode:* One-Way Drop\n"}${b.vehicleNumber ? `🚘 *Vehicle Reg No:* ${b.vehicleNumber}\n` : ""}${b.driverName ? `👨‍✈️ *Driver Assigned:* ${b.driverName} (${b.driverPhone || "Will call you shortly"})\n` : "👨‍✈️ *Driver Details:* Will be dispatched before departure\n"}
💰 *FARE DETAILS:*
• Base Fare: ₹${baseFare.toLocaleString("en-IN")}
• Driver Allowance: ₹${allowance.toLocaleString("en-IN")}
${toll > 0 ? `• Toll Charges: ₹${toll.toLocaleString("en-IN")}\n` : ""}${other > 0 ? `• Other Charges${b.otherChargesNote ? ` (${b.otherChargesNote})` : ""}: ₹${other.toLocaleString("en-IN")}\n` : ""}• Total Fare: ₹${fare.toLocaleString("en-IN")}
• Advance Paid: ₹${advance.toLocaleString("en-IN")}
• *Balance Payable to Driver:* ₹${balance.toLocaleString("en-IN")}
━━━━━━━━━━━━━━━━━━━━━━
Have a pleasant and safe journey with us!
📞 24/7 Helpline: +91 90252 32453
🌐 www.pondytourstravels.co.in`;

    trackAnalyticsEvent("admin_customer_whatsapp_dispatch", "/admin", {
      booking_id: b.bookingId,
      customer_phone: cleanPhone,
      fare: fare,
    });

    const url = `https://api.whatsapp.com/send?phone=${cleanPhone}&text=${encodeURIComponent(message)}`;
    window.open(url, "_blank");
    toast.success(`Opening WhatsApp voucher for ${b.customerName}`);
  };

  const handleConvertLead = async (leadId) => {
    const res = await convertLeadToBooking(leadId);
    if (res.success) {
      toast.success(res.message || "Lead converted to confirmed booking!");
      loadLeads();
      loadBookings();
      loadStats();
    } else {
      toast.error(res.error || "Failed to convert lead");
    }
  };

  const handleSaveBookingModal = async (e, force = false, sendDriverWhatsApp = false) => {
    if (e) e.preventDefault();
    if (!editingBooking) return;
    setSavingBooking(true);
    const baseFare = roundVal(editingBooking.baseFare);
    const driverAllowance = roundVal(editingBooking.driverAllowance);
    const tollCharges = roundVal(editingBooking.tollCharges);
    const otherCharges = roundVal(editingBooking.otherCharges);
    const actualFare = baseFare + driverAllowance + tollCharges + otherCharges;
    const advancePaid = roundVal(editingBooking.advancePaid);
    const balanceAmount = roundVal(editingBooking.balanceAmount ?? Math.max(0, actualFare - advancePaid));

    let finalStatus = editingBooking.status;
    if (
      (editingBooking.driverName || editingBooking.driverPhone) &&
      (finalStatus === "pending" || finalStatus === "confirmed" || finalStatus === "quotation_sent")
    ) {
      finalStatus = "driver_assigned";
    }

    try {
      const res = await updateBookingDetails(editingBooking.id, {
        status: finalStatus,
        driverName: editingBooking.driverName,
        driverPhone: editingBooking.driverPhone,
        vehicleNumber: editingBooking.vehicleNumber,
        baseFare,
        driverAllowance,
        tollCharges,
        otherCharges,
        otherChargesNote: editingBooking.otherChargesNote || "",
        actualFare,
        advancePaid,
        balanceAmount,
        adminNotes: editingBooking.adminNotes,
        cancellationReason: editingBooking.cancellationReason,
        force: force,
      });

      if (res.hasConflict) {
        if (window.confirm(`${res.conflictMessage}\n\nClick OK to confirm overlapping assignment.`)) {
          return handleSaveBookingModal(null, true, sendDriverWhatsApp);
        } else {
          setSavingBooking(false);
          return;
        }
      }

      if (res.success) {
        toast.success(`Booking ${editingBooking.bookingId} updated successfully`);
        
        const updatedBookingObj = {
          ...editingBooking,
          status: finalStatus,
          actualFare,
          advancePaid,
          balanceAmount,
        };

        if (sendDriverWhatsApp && editingBooking.driverPhone) {
          handleSendDriverWhatsApp(updatedBookingObj);
        }

        setEditingBooking(null);
        loadBookings();
        loadStats();
      } else {
        toast.error(res.error || "Failed to update booking");
      }
    } catch {
      toast.error("Network error while updating booking");
    } finally {
      setSavingBooking(false);
    }
  };

  // Driver Management Handlers (Full CRUD + Admin Password Reset)
  const openCreateDriverModal = () => {
    setEditingDriver(null);
    setShowDriverPassword(false);
    setNewDriver({
      name: "",
      phone: "",
      newPassword: "",
      recoveryPin: "",
      city: "Pondicherry",
      emergencyContact: "",
      experienceYears: 1,
      licenseNumber: "",
      licenseExpiry: "",
      aadhaarNumber: "",
      vehicleCategory: "sedan",
      vehicleModel: "",
      vehicleNumber: "",
      rcNumber: "",
      insuranceExpiry: "",
      fitnessExpiry: "",
      status: "active",
      documentsApproved: true,
    });
    setDriverModalOpen(true);
  };

  const openEditDriverModal = (d) => {
    setEditingDriver(d);
    setShowDriverPassword(false);
    setNewDriver({
      name: d.name || "",
      phone: d.phone || "",
      newPassword: "",
      recoveryPin: "",
      city: d.city || "Pondicherry",
      emergencyContact: d.emergencyContact || "",
      experienceYears: d.experienceYears ?? 1,
      licenseNumber: d.licenseNumber || "",
      licenseExpiry: d.licenseExpiry || "",
      aadhaarNumber: d.aadhaarNumber || "",
      vehicleCategory: d.vehicleCategory || "sedan",
      vehicleModel: d.vehicleModel || "",
      vehicleNumber: d.vehicleNumber || "",
      rcNumber: d.rcNumber || "",
      insuranceExpiry: d.insuranceExpiry || "",
      fitnessExpiry: d.fitnessExpiry || "",
      status: d.status || "active",
      documentsApproved: Boolean(d.documentsApproved),
    });
    setDriverModalOpen(true);
  };

  const handleCreateOrUpdateDriver = async (e) => {
    e.preventDefault();
    if (!newDriver.name || !newDriver.phone) {
      toast.error("Driver Name and Phone are required");
      return;
    }
    if (newDriver.newPassword && newDriver.newPassword.trim().length < 6) {
      toast.error("Driver password must be at least 6 characters");
      return;
    }
    setSavingDriver(true);
    const res = editingDriver
      ? await updateAdminDriver(editingDriver.id, newDriver)
      : await createAdminDriver(newDriver);
    if (res.success) {
      toast.success(
        editingDriver
          ? newDriver.newPassword
            ? `Driver ${newDriver.name} updated & password reset`
            : `Driver ${newDriver.name} updated successfully`
          : `Driver ${newDriver.name} registered successfully`
      );
      setDriverModalOpen(false);
      setEditingDriver(null);
      loadDrivers();
    } else {
      toast.error(res.error || "Failed to save driver");
    }
    setSavingDriver(false);
  };

  const handleDeleteDriver = async (d) => {
    if (!window.confirm(`Delete driver "${d.name}" (${d.phone}) permanently?`)) {
      return;
    }
    const res = await deleteAdminDriver(d.id);
    if (res.success) {
      toast.success(`Driver ${d.name} removed`);
      setDrivers((prev) => prev.filter((item) => item.id !== d.id));
    } else {
      toast.error(res.error || "Failed to delete driver");
    }
  };

  const handleUpdateDriverStatus = async (driverId, newStatus) => {
    const res = await updateAdminDriver(driverId, { status: newStatus });
    if (res.success) {
      toast.success("Driver status updated");
      setDrivers((prev) => prev.map((d) => d.id === driverId ? { ...d, status: newStatus } : d));
    } else {
      toast.error(res.error || "Failed to update driver status");
    }
  };

  const handleToggleDriverDocApproval = async (driverId, currentVal) => {
    const res = await updateAdminDriver(driverId, { documentsApproved: !currentVal });
    if (res.success) {
      toast.success(!currentVal ? "Driver documents approved!" : "Driver documents set to pending");
      setDrivers((prev) => prev.map((d) => d.id === driverId ? { ...d, documentsApproved: !currentVal } : d));
    } else {
      toast.error(res.error || "Failed to update documents approval");
    }
  };

  const openReviewDriverModal = async (driverObj) => {
    setReviewingDriver(driverObj);
    setReviewNotes(driverObj.adminNotes || "");
    setLoadingKycDocs(true);
    const docRes = await fetchAdminDriverKycDocuments(driverObj.id);
    setLoadingKycDocs(false);
    if (docRes?.success) {
      setReviewingDriver((prev) =>
        prev && prev.id === driverObj.id
          ? {
              ...prev,
              kycFiles: docRes.kycFiles || {},
              aadhaarNumberMasked: docRes.aadhaarNumberMasked || prev.aadhaarNumberMasked,
              licenseNumber: docRes.licenseNumber || prev.licenseNumber,
            }
          : prev
      );
    }
  };

  const handleSaveBookingCorrection = async () => {
    if (!editingBooking) return;
    const reason = correctionReason.trim();
    if (!reason) {
      toast.error("Please enter a correction reason for the audit trail.");
      return;
    }
    setSavingCorrection(true);
    const baseFare = roundVal(editingBooking.baseFare);
    const driverAllowance = roundVal(editingBooking.driverAllowance);
    const tollCharges = roundVal(editingBooking.tollCharges);
    const otherCharges = roundVal(editingBooking.otherCharges);
    const advancePaid = roundVal(editingBooking.advancePaid);
    const res = await submitBookingCorrection(editingBooking.id, {
      status: editingBooking.status,
      driverName: editingBooking.driverName,
      driverPhone: editingBooking.driverPhone,
      vehicleNumber: editingBooking.vehicleNumber,
      baseFare,
      driverAllowance,
      tollCharges,
      otherCharges,
      otherChargesNote: editingBooking.otherChargesNote || "",
      advancePaid,
      balanceAmount: roundVal(editingBooking.balanceAmount ?? Math.max(0, baseFare + driverAllowance + tollCharges + otherCharges - advancePaid)),
      adminNotes: editingBooking.adminNotes,
      cancellationReason: editingBooking.cancellationReason,
      correctionReason: reason,
    });
    setSavingCorrection(false);
    if (res?.success) {
      toast.success(res.message || "Superuser correction saved & logged.");
      setCorrectionMode(false);
      setCorrectionReason("");
      setEditingBooking(null);
      loadBookings();
      loadStats();
    } else {
      toast.error(res?.error || "Correction failed (requires Superuser access).");
    }
  };

  const handleReviewDriver = async (driverId, approved, statusVal) => {
    setSavingReview(true);
    const res = await updateAdminDriver(driverId, {
      documentsApproved: approved,
      status: statusVal,
      adminReviewNotes: reviewNotes,
    });
    if (res.success) {
      toast.success(approved ? "Driver application approved & partner activated!" : "Application rejected / resubmission requested.");
      setReviewingDriver(null);
      setReviewNotes("");
      loadDrivers();
    } else {
      toast.error(res.error || "Failed to submit review");
    }
    setSavingReview(false);
  };

  const handleRunAiVerification = async (driverId) => {
    setRunningAiVerify(true);
    const res = await runAdminDriverAiVerify(driverId);
    if (res.success) {
      toast.success(
        `AI Verification completed: ${(res.aiVerificationStatus || "").toUpperCase()} (${res.aiVerificationScore ?? 0}/100)`
      );
      const updatedFields = {
        aiVerificationStatus: res.aiVerificationStatus,
        aiVerificationScore: res.aiVerificationScore,
        aiVerificationReport: res.aiVerificationReport,
        aiVerifiedAt: res.aiVerifiedAt,
      };
      setReviewingDriver((prev) => (prev && prev.id === driverId ? { ...prev, ...updatedFields } : prev));
      setDrivers((prev) => prev.map((d) => (d.id === driverId ? { ...d, ...updatedFields } : d)));
    } else {
      const updatedFields = {
        aiVerificationStatus: res.aiVerificationStatus || "error",
        aiVerificationScore: res.aiVerificationScore ?? null,
        aiVerificationReport: res.aiVerificationReport || { summary: res.error },
      };
      setReviewingDriver((prev) => (prev && prev.id === driverId ? { ...prev, ...updatedFields } : prev));
      toast.error(res.error || res.aiVerificationReport?.summary || "AI verification failed");
    }
    setRunningAiVerify(false);
  };

  const handleSaveAiSettings = async (e) => {
    e.preventDefault();
    setSavingSettings(true);
    const payload = {
      nvidiaVisionModel: aiSettings.nvidiaVisionModel,
      contactPhone: aiSettings.contactPhone,
      contactWhatsapp: aiSettings.contactWhatsapp,
      officeAddress: aiSettings.officeAddress,
    };
    if (nvidiaApiKeyInput.trim()) {
      payload.nvidiaApiKey = nvidiaApiKeyInput.trim();
    }
    const res = await updateAdminSettings(payload);
    if (res.success) {
      toast.success(res.message || "AI & Portal settings saved!");
      setNvidiaApiKeyInput("");
      setAiSettings((prev) => ({
        ...prev,
        hasNvidiaApiKey: Boolean(res.hasNvidiaApiKey),
        nvidiaApiKeyMasked: res.nvidiaApiKeyMasked || "",
        nvidiaVisionModel: res.nvidiaVisionModel || prev.nvidiaVisionModel,
      }));
    } else {
      toast.error(res.error || "Failed to save settings");
    }
    setSavingSettings(false);
  };

  const handleClearNvidiaKey = async () => {
    if (!window.confirm("Remove the saved NVIDIA API key from the backend?")) return;
    setSavingSettings(true);
    const res = await updateAdminSettings({ nvidiaApiKey: "", clearNvidiaApiKey: true });
    if (res.success) {
      toast.success("NVIDIA API key removed");
      setAiSettings((prev) => ({ ...prev, hasNvidiaApiKey: false, nvidiaApiKeyMasked: "" }));
    } else {
      toast.error(res.error || "Failed to remove key");
    }
    setSavingSettings(false);
  };

  // Vehicle Management Handlers
  const openAddVehicleModal = () => {
    setEditingVehicle(null);
    setNewVehicle({
      category: "sedan",
      modelName: "",
      registrationNumber: "",
      assignedDriverId: "",
      insuranceExpiry: "",
      fitnessExpiry: "",
      rcExpiry: "",
      permitExpiry: "",
      pucExpiry: "",
      status: "active",
    });
    setVehicleModalOpen(true);
  };

  const openEditVehicleModal = (v) => {
    setEditingVehicle(v);
    setNewVehicle({
      category: v.category || "sedan",
      modelName: v.modelName || "",
      registrationNumber: v.registrationNumber || "",
      assignedDriverId: v.assignedDriverId || "",
      insuranceExpiry: v.insuranceExpiry || "",
      fitnessExpiry: v.fitnessExpiry || "",
      rcExpiry: v.rcExpiry || "",
      permitExpiry: v.permitExpiry || "",
      pucExpiry: v.pucExpiry || "",
      status: v.status || "active",
    });
    setVehicleModalOpen(true);
  };

  const handleCreateOrUpdateVehicle = async (e) => {
    e.preventDefault();
    if (!newVehicle.modelName || !newVehicle.registrationNumber) {
      toast.error("Model Name and Registration Number are required");
      return;
    }
    setSavingVehicle(true);
    const res = editingVehicle
      ? await updateAdminVehicle(editingVehicle.id, newVehicle)
      : await createAdminVehicle(newVehicle);
    if (res.success) {
      toast.success(
        editingVehicle
          ? `Vehicle ${newVehicle.registrationNumber} updated`
          : `Vehicle ${newVehicle.registrationNumber} added to fleet`
      );
      setVehicleModalOpen(false);
      setEditingVehicle(null);
      loadVehicles();
    } else {
      toast.error(res.error || "Failed to save vehicle");
    }
    setSavingVehicle(false);
  };

  const handleUpdateVehicleStatus = async (vehicleId, newStatus) => {
    const res = await updateAdminVehicle(vehicleId, { status: newStatus });
    if (res.success) {
      toast.success("Vehicle status updated");
      setVehicles((prev) => prev.map((v) => v.id === vehicleId ? { ...v, status: newStatus } : v));
    } else {
      toast.error(res.error || "Failed to update vehicle status");
    }
  };

  // Partner & Aggregator Ride Import Handlers
  const handleParsePartnerText = async () => {
    if (!partnerRawText.trim()) {
      toast.error("Paste the partner SMS or WhatsApp dispatch message first");
      return;
    }
    setParsingPartnerText(true);
    const res = await parsePartnerRideText(partnerRawText);
    if (res.success && res.parsed) {
      const p = res.parsed;
      setPartnerForm((prev) => ({
        ...prev,
        source: p.source || prev.source,
        externalBookingRef: p.externalBookingRef || prev.externalBookingRef,
        customerName: p.customerName || prev.customerName,
        customerPhone: p.customerPhone || prev.customerPhone,
        pickup: p.pickup || prev.pickup,
        drop: p.drop || prev.drop,
        travelDate: p.travelDate || prev.travelDate,
        preferredTime: p.preferredTime || prev.preferredTime,
        tripType: p.tripType || prev.tripType,
        vehicleType: p.vehicleType || prev.vehicleType,
        baseFare: p.baseFare ?? prev.baseFare,
        driverAllowance: p.driverAllowance ?? prev.driverAllowance,
        tollCharges: p.tollCharges ?? prev.tollCharges,
        adminNotes: partnerRawText.slice(0, 350),
      }));
      toast.success("Extracted ride details — verify fields and click Import & Dispatch");
    } else {
      toast.error(res.error || "Could not parse text");
    }
    setParsingPartnerText(false);
  };

  const handlePartnerCsvFile = (e) => {
    const file = e.target.files?.[0];
    if (!file) return;
    const reader = new FileReader();
    reader.onload = () => {
      const parsed = parseCsvTextToRides(String(reader.result || ""));
      setPartnerCsvRows(parsed);
      if (parsed.length === 0) {
        toast.error("No valid rows found. Make sure CSV has Pickup and Drop columns.");
      } else {
        toast.success(`Loaded ${parsed.length} rides from CSV`);
      }
    };
    reader.readAsText(file);
  };

  const handleSubmitPartnerImport = async (e) => {
    e.preventDefault();
    setImportingPartner(true);
    let res;
    if (partnerImportMode === "csv") {
      if (partnerCsvRows.length === 0) {
        toast.error("Upload a valid CSV file with Pickup and Drop columns first");
        setImportingPartner(false);
        return;
      }
      res = await importPartnerBookings({ rides: partnerCsvRows });
    } else {
      if (!partnerForm.pickup.trim() || !partnerForm.drop.trim()) {
        toast.error("Pickup and Drop locations are required");
        setImportingPartner(false);
        return;
      }
      res = await importPartnerBookings(partnerForm);
    }

    if (res.success) {
      toast.success(`Imported ${res.importedCount} ride(s) into Dispatch!`);
      setPartnerModalOpen(false);
      setPartnerRawText("");
      setPartnerCsvRows([]);
      loadBookings();
      loadStats();
    } else {
      toast.error(res.error || "Failed to import partner ride");
    }
    setImportingPartner(false);
  };

  // Reports Filter & CSV Export Handlers
  const handleApplyReportPreset = (preset) => {
    setReportDatePreset(preset);
    const now = new Date();
    const fmt = (d) => d.toISOString().slice(0, 10);
    let start = "";
    let end = "";
    if (preset === "today") {
      start = fmt(now);
      end = fmt(now);
    } else if (preset === "week") {
      const d = new Date(now);
      const day = d.getDay();
      const diff = d.getDate() - day + (day === 0 ? -6 : 1);
      d.setDate(diff);
      start = fmt(d);
      end = fmt(now);
    } else if (preset === "month") {
      start = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, "0")}-01`;
      end = fmt(now);
    }
    setReportStartDate(start);
    setReportEndDate(end);
    loadReports({ startDate: start, endDate: end, source: reportSourceFilter });
  };

  const handleExportCsv = async (reportType) => {
    setExportingCsv(reportType);
    const res = await downloadAdminReportsCsv(reportType, {
      startDate: reportStartDate,
      endDate: reportEndDate,
      source: reportSourceFilter,
      maskPii: maskPiiCsv,
    });
    if (res.success) {
      toast.success(reportType === "drivers" ? "Driver Settlement CSV downloaded" : "Bookings CSV downloaded");
    } else {
      toast.error(res.error || "CSV export failed");
    }
    setExportingCsv("");
  };

  // Pricing Matrix Handlers
  const handleSavePricing = async () => {
    setSavingPricing(true);
    const res = await saveAdminPricing(pricingList);
    if (res.success) {
      toast.success("Vehicle pricing matrix updated live in PostgreSQL!");
    } else {
      toast.error(res.error || "Failed to save pricing");
    }
    setSavingPricing(false);
  };

  const handlePricingFieldChange = (index, field, value) => {
    setPricingList((prev) => {
      const next = [...prev];
      next[index] = { ...next[index], [field]: value };
      return next;
    });
  };

  // Filtered Bookings for the upgraded Bookings tab
  const filteredBookings = bookings.filter((b) => {
    if (bookingStatusFilter !== "all" && b.status !== bookingStatusFilter) return false;
    if (bookingTripTypeFilter !== "all" && b.tripType !== bookingTripTypeFilter) return false;
    if (bookingSourceFilter !== "all" && (b.source || "website") !== bookingSourceFilter) return false;
    if (bookingSearch.trim() !== "") {
      const q = bookingSearch.toLowerCase();
      const matchName = b.customerName?.toLowerCase().includes(q);
      const matchId = b.bookingId?.toLowerCase().includes(q);
      const matchRef = b.externalBookingRef?.toLowerCase().includes(q);
      const matchRoute = (b.pickup + " " + b.drop).toLowerCase().includes(q);
      const matchDriver = b.driverName?.toLowerCase().includes(q);
      return matchName || matchId || matchRef || matchRoute || matchDriver;
    }
    return true;
  });

  const handleEnterDriveMode = async () => {
    let res = await adminActAsDriver({});
    if (!res?.success && res?.error?.toLowerCase().includes("mobile")) {
      const phoneInput = window.prompt("Enter your 10-digit Owner-Driver mobile number:");
      if (!phoneInput) return;
      res = await adminActAsDriver({
        name: currentUser?.username || "Owner Driver",
        phone: phoneInput.trim(),
      });
    }
    if (res?.success && res.driverToken && res.driver) {
      setDriverSession(res.driverToken, res.driver);
      toast.success("Switched to Owner-Driver Mode");
      navigate("/driver");
    } else {
      toast.error(res?.error || "Could not switch to Drive Mode");
    }
  };

  return (
    <div className="min-h-screen bg-background flex flex-col text-foreground font-sans antialiased">
      {/* Top Navbar - Sticky & Clean */}
      <header className="bg-card border-b border-border sticky top-0 z-40 shadow-sm backdrop-blur-md">
        <div className="container mx-auto px-3 sm:px-4 py-3 flex items-center justify-between gap-2">
          <div className="flex items-center gap-2 sm:gap-3 min-w-0">
            <img
              src="/images/logo/light.png?v=2"
              alt="Pondy Tours Logo"
              className="w-8 h-8 sm:w-10 sm:h-10 rounded-full object-cover shadow-sm shrink-0"
            />
            <div className="min-w-0">
              <h1 className="text-xs sm:text-base font-black uppercase tracking-tight text-foreground flex items-center gap-1.5 sm:gap-2 truncate">
                <span className="truncate">Pondy Tours</span>
                <span className="text-primary text-[9px] sm:text-xs px-1.5 sm:px-2 py-0.5 bg-primary/10 rounded-full font-bold shrink-0">
                  Admin
                </span>
              </h1>
              <p className="text-[10px] text-muted-foreground font-semibold hidden sm:block">
                Taxi Dispatch & Fleet Management Platform
              </p>
            </div>
          </div>

          <div className="flex items-center gap-1.5 sm:gap-3 shrink-0">
            <button
              type="button"
              onClick={handleEnterDriveMode}
              className="inline-flex items-center gap-1 text-[11px] sm:text-xs font-black bg-indigo-500/10 hover:bg-indigo-500/20 text-indigo-700 dark:text-indigo-300 px-2.5 sm:px-3 py-1.5 rounded-lg border border-indigo-500/25 transition-colors touch-manipulation"
              title="Switch into Owner-Driver Mode without logging out"
            >
              <Car className="w-3.5 h-3.5" />
              <span className="hidden sm:inline">Drive Mode</span>
            </button>
            <NotificationBell role="admin" />
            <Link
              to="/"
              target="_blank"
              rel="noreferrer"
              className="hidden md:inline-flex items-center gap-1.5 text-xs font-bold text-muted-foreground hover:text-primary transition-colors px-3 py-1.5 rounded-lg border border-border"
            >
              <span>View Customer Site</span>
              <ExternalLink className="w-3.5 h-3.5" />
            </Link>

            <div className="flex items-center gap-2 border-l border-border pl-2 sm:pl-3">
              <span className="text-xs font-bold text-muted-foreground hidden sm:inline">
                Hi, <span className="text-foreground">{currentUser?.username || "Admin"}</span>
              </span>
              <button
                onClick={handleLogout}
                className="p-2 text-muted-foreground hover:text-destructive hover:bg-destructive/10 rounded-lg transition-colors"
                title="Sign Out"
              >
                <LogOut className="w-4 h-4" />
              </button>
            </div>
          </div>
        </div>
      </header>

      {/* Main Content Area */}
      <main className="container mx-auto px-3 sm:px-4 py-4 sm:py-6 flex-1 space-y-5 max-w-7xl">
        
        {/* ============================================================== */}
        {/* 1. FOUR STATISTIC CARDS (Exact Layout from Specification)      */}
        {/* ============================================================== */}
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-3 sm:gap-4">
          {/* CARD 1: Today's Enquiries */}
          <div className="bg-card border border-border rounded-2xl p-3.5 sm:p-5 shadow-card hover:border-primary/40 transition-colors">
            <div className="flex items-center justify-between mb-1.5 sm:mb-2">
              <span className="text-[11px] sm:text-xs font-black uppercase text-muted-foreground tracking-wide">
                Today's Enquiries
              </span>
              <div className="w-7 h-7 sm:w-8 sm:h-8 rounded-lg bg-primary/10 flex items-center justify-center text-primary">
                <Users className="w-4 h-4" />
              </div>
            </div>
            <p className="text-2xl sm:text-3xl font-black text-foreground">
              {stats.todayLeads || 0}
            </p>
            <p className="text-[10px] sm:text-[11px] text-muted-foreground mt-1 font-semibold flex items-center gap-1">
              <span>Total: <strong className="text-foreground">{stats.totalLeads || 0}</strong></span>
              <span>•</span>
              <span className="text-primary">New: {stats.newEnquiries || 0}</span>
            </p>
          </div>

          {/* CARD 2: Pending Bookings */}
          <div className="bg-card border border-border rounded-2xl p-3.5 sm:p-5 shadow-card hover:border-amber-500/40 transition-colors">
            <div className="flex items-center justify-between mb-1.5 sm:mb-2">
              <span className="text-[11px] sm:text-xs font-black uppercase text-muted-foreground tracking-wide">
                Pending Bookings
              </span>
              <div className="w-7 h-7 sm:w-8 sm:h-8 rounded-lg bg-amber-500/10 flex items-center justify-center text-amber-500">
                <Clock3 className="w-4 h-4" />
              </div>
            </div>
            <p className="text-2xl sm:text-3xl font-black text-foreground">
              {stats.pendingBookings || 0}
            </p>
            <p className="text-[10px] sm:text-[11px] text-amber-600 dark:text-amber-400 mt-1 font-semibold">
              Awaiting confirmation / driver
            </p>
          </div>

          {/* CARD 3: Active Trips */}
          <div className="bg-card border border-border rounded-2xl p-3.5 sm:p-5 shadow-card hover:border-blue-500/40 transition-colors">
            <div className="flex items-center justify-between mb-1.5 sm:mb-2">
              <span className="text-[11px] sm:text-xs font-black uppercase text-muted-foreground tracking-wide">
                Active Trips
              </span>
              <div className="w-7 h-7 sm:w-8 sm:h-8 rounded-lg bg-blue-500/10 flex items-center justify-center text-blue-500">
                <Car className="w-4 h-4" />
              </div>
            </div>
            <p className="text-2xl sm:text-3xl font-black text-foreground">
              {stats.activeTrips || stats.activeBookings || 0}
            </p>
            <p className="text-[10px] sm:text-[11px] text-blue-600 dark:text-blue-400 mt-1 font-semibold">
              Confirmed & In-Progress
            </p>
          </div>

          {/* CARD 4: Completed Trips */}
          <div className="bg-card border border-border rounded-2xl p-3.5 sm:p-5 shadow-card hover:border-green-500/40 transition-colors">
            <div className="flex items-center justify-between mb-1.5 sm:mb-2">
              <span className="text-[11px] sm:text-xs font-black uppercase text-muted-foreground tracking-wide">
                Completed Trips
              </span>
              <div className="w-7 h-7 sm:w-8 sm:h-8 rounded-lg bg-green-500/10 flex items-center justify-center text-green-500">
                <CheckCircle className="w-4 h-4" />
              </div>
            </div>
            <p className="text-2xl sm:text-3xl font-black text-foreground">
              {stats.completedTrips || stats.completedBookings || 0}
            </p>
            <p className="text-[10px] sm:text-[11px] text-muted-foreground mt-1 font-semibold flex items-center gap-1">
              <span>Conv: <strong className="text-green-600">{stats.conversionRate || 0}%</strong></span>
              <span>•</span>
              <span>Clicks: {stats.whatsappClicks || 0}</span>
            </p>
          </div>
        </div>

        {/* ============================================================== */}
        {/* 2. NAVIGATION BAR (Clean, Horizontal Scrollable on Mobile)     */}
        {/* ============================================================== */}
        <div className="bg-card border border-border rounded-2xl p-1.5 sm:p-2 shadow-sm overflow-x-auto no-scrollbar">
          <div className="flex items-center gap-1 sm:gap-2 min-w-max">
            {[
              { id: "leads", label: "Enquiries & Leads", icon: Users, count: stats.todayLeads },
              { id: "bookings", label: "Bookings & Dispatch", icon: Car, count: stats.pendingBookings },
              { id: "livemap", label: "Live Fleet Map", icon: MapPin },
              { id: "drivers", label: "Drivers", icon: UserCheck, count: drivers.length },
              { id: "vehicles", label: "Vehicles", icon: Layers, count: vehicles.length },
              { id: "pricing", label: "Vehicle Pricing", icon: IndianRupee },
              { id: "reports", label: "Reports", icon: BarChart3 },
              { id: "settings", label: "AI & Settings", icon: Settings },
            ].map((tab) => {
              const Icon = tab.icon;
              const isActive = activeTab === tab.id;
              return (
                <button
                  key={tab.id}
                  onClick={() => setActiveTab(tab.id)}
                  className={`flex items-center gap-2 px-3 sm:px-4 py-2 sm:py-2.5 rounded-xl whitespace-nowrap transition-all font-black text-xs min-h-[38px] ${
                    isActive
                      ? "bg-primary text-primary-foreground shadow-sm"
                      : "text-muted-foreground hover:text-foreground hover:bg-muted"
                  }`}
                >
                  <Icon className="w-3.5 h-3.5 sm:w-4 sm:h-4" />
                  <span>{tab.label}</span>
                  {tab.count !== undefined && tab.count > 0 && (
                    <span
                      className={`px-1.5 py-0.5 rounded-full text-[10px] font-black ${
                        isActive ? "bg-white/25 text-white" : "bg-primary/15 text-primary"
                      }`}
                    >
                      {tab.count}
                    </span>
                  )}
                </button>
              );
            })}
          </div>
        </div>

        {/* ============================================================== */}
        {/* TAB 2B: LIVE FLEET GPS MAP                                     */}
        {/* ============================================================== */}
        {activeTab === "livemap" && <AdminLiveFleetMapTab />}

        {/* ============================================================== */}
        {/* TAB 1: ENQUIRIES & LEADS                                       */}
        {/* ============================================================== */}
        {activeTab === "leads" && (
          <div className="space-y-4 animate-fade-in">
            {/* Filter and Search Bar */}
            <div className="bg-card p-3 sm:p-4 rounded-2xl border border-border flex flex-col md:flex-row gap-3 items-stretch md:items-center justify-between">
              <div className="flex items-center gap-2 flex-1">
                <div className="relative flex-1">
                  <Search className="w-4 h-4 absolute left-3 top-1/2 -translate-y-1/2 text-muted-foreground" />
                  <input
                    type="text"
                    placeholder="Search by customer name, phone, pickup, drop..."
                    value={leadSearch}
                    onChange={(e) => setLeadSearch(e.target.value)}
                    onKeyDown={(e) => e.key === "Enter" && loadLeads()}
                    className="w-full pl-9 pr-4 py-2 bg-background border border-border rounded-xl text-xs font-semibold focus:outline-none focus:ring-2 focus:ring-primary/40"
                  />
                </div>
                <button
                  onClick={loadLeads}
                  disabled={loadingLeads}
                  className="px-3 py-2 bg-primary/10 hover:bg-primary/20 text-primary font-bold rounded-xl text-xs flex items-center gap-1.5 transition-colors shrink-0"
                >
                  <RefreshCw className={`w-3.5 h-3.5 ${loadingLeads ? "animate-spin" : ""}`} />
                  <span className="hidden sm:inline">Refresh</span>
                </button>
              </div>

              {/* Status & Source Filter Chips */}
              <div className="flex items-center gap-1.5 overflow-x-auto no-scrollbar py-0.5">
                <select
                  value={leadSourceFilter}
                  onChange={(e) => setLeadSourceFilter(e.target.value)}
                  className="bg-muted border border-border rounded-lg px-2 py-1.5 text-[11px] font-bold text-foreground"
                >
                  {SOURCE_OPTIONS.map((opt) => (
                    <option key={opt.value} value={opt.value}>{opt.label}</option>
                  ))}
                </select>
                <Filter className="w-3.5 h-3.5 text-muted-foreground shrink-0 hidden sm:inline" />
                {["all", "enquiry", "whatsapp_clicked", "contacted", "converted", "lost"].map((st) => (
                  <button
                    key={st}
                    onClick={() => setLeadStatusFilter(st)}
                    className={`text-[11px] font-bold px-2.5 py-1.5 rounded-lg uppercase tracking-wider whitespace-nowrap transition-colors ${
                      leadStatusFilter === st
                        ? "bg-primary text-primary-foreground font-black"
                        : "bg-muted text-muted-foreground hover:text-foreground"
                    }`}
                  >
                    {st.replace("_", " ")}
                  </button>
                ))}
              </div>
            </div>

            {/* Leads Table / Card List */}
            <div className="bg-card border border-border rounded-2xl overflow-hidden shadow-card">
              <div className="overflow-x-auto">
                <table className="w-full text-left text-xs">
                  <thead className="bg-muted/70 text-muted-foreground uppercase font-black tracking-wider text-[10px] border-b border-border">
                    <tr>
                      <th className="p-3">Customer</th>
                      <th className="p-3">Route Details</th>
                      <th className="p-3">Trip Date & Time</th>
                      <th className="p-3">Vehicle & Fare</th>
                      <th className="p-3">Enquiry Status</th>
                      <th className="p-3 text-right">Quick WhatsApp</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-border">
                    {loadingLeads ? (
                      <tr>
                        <td colSpan={6} className="p-8 text-center text-muted-foreground">
                          <RefreshCw className="w-5 h-5 animate-spin mx-auto mb-2 text-primary" />
                          <span>Loading enquiries...</span>
                        </td>
                      </tr>
                    ) : leads.length === 0 ? (
                      <tr>
                        <td colSpan={6} className="p-8 text-center text-muted-foreground font-semibold">
                          No customer enquiries found matching the selected filter.
                        </td>
                      </tr>
                    ) : (
                      leads.map((lead) => (
                        <tr key={lead.id} className="hover:bg-muted/40 transition-colors">
                          <td className="p-3">
                            <div className="flex items-center gap-1.5 flex-wrap">
                              <p className="font-bold text-foreground text-sm">{lead.customerName}</p>
                              <span className={`text-[9px] font-black uppercase px-1.5 py-0.5 rounded-full ${getSourceBadgeMeta(lead.source).cls}`}>
                                {getSourceBadgeMeta(lead.source).label}
                              </span>
                            </div>
                            <a href={`tel:${lead.customerPhone}`} className="text-muted-foreground hover:text-primary font-semibold flex items-center gap-1 mt-0.5">
                              <Phone className="w-3 h-3 text-primary" />
                              <span>{lead.customerPhone}</span>
                            </a>
                            {lead.externalBookingRef && (
                              <span className="inline-block text-[10px] font-mono font-bold text-muted-foreground mt-0.5">
                                Ref: {lead.externalBookingRef}
                              </span>
                            )}
                          </td>

                          <td className="p-3">
                            <div className="flex items-center gap-1.5 font-bold text-foreground">
                              <span className="truncate max-w-[140px]">{lead.pickup}</span>
                              <span className="text-primary font-black">➔</span>
                              <span className="truncate max-w-[140px]">{lead.drop}</span>
                            </div>
                            <span className="text-[10px] text-muted-foreground font-semibold uppercase">
                              {lead.tripType === "round" ? "Round Trip" : "One-Way"} • {lead.distanceKm} km
                            </span>
                          </td>

                          <td className="p-3 font-semibold text-muted-foreground">
                            <div className="flex items-center gap-1 text-foreground font-bold">
                              <Calendar className="w-3 h-3 text-primary" />
                              <span>{lead.travelDate}</span>
                            </div>
                            <div className="flex items-center gap-1 text-[11px] mt-0.5">
                              <Clock className="w-3 h-3" />
                              <span>{lead.preferredTime}</span>
                            </div>
                          </td>

                          <td className="p-3 font-semibold">
                            <p className="uppercase text-[11px] font-black text-foreground">
                              {lead.vehicleType}
                            </p>
                            <p className="text-sm font-black text-primary">₹{lead.estimatedFare}</p>
                          </td>

                          <td className="p-3">
                            <select
                              value={lead.status}
                              onChange={(e) => handleLeadStatusChange(lead.id, e.target.value)}
                              className="bg-background border border-border rounded-lg px-2 py-1 text-xs font-bold focus:outline-none focus:ring-1 focus:ring-primary cursor-pointer"
                            >
                              <option value="enquiry">New Enquiry</option>
                              <option value="whatsapp_clicked">WhatsApp Clicked</option>
                              <option value="contacted">Contacted</option>
                              <option value="quotation_sent">Quotation Sent</option>
                              <option value="converted">Converted</option>
                              <option value="lost">Lost</option>
                            </select>
                          </td>

                          <td className="p-3 text-right whitespace-nowrap space-x-1.5">
                            {lead.status !== "converted" && (
                              <button
                                onClick={() => handleConvertLead(lead.id)}
                                className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-xl bg-primary hover:bg-primary/95 text-primary-foreground font-black text-xs transition-colors shadow-sm"
                                title="Convert this enquiry directly into a confirmed booking"
                              >
                                <CheckCircle2 className="w-3.5 h-3.5" />
                                <span>Confirm Booking</span>
                              </button>
                            )}

                            <a
                              href={`https://wa.me/${cleanPhoneForWhatsApp(lead.customerPhone)}?text=${encodeURIComponent(
                                `Hello ${lead.customerName}, regarding your Pondy Tours ride enquiry from ${lead.pickup} to ${lead.drop}:`
                              )}`}
                              target="_blank"
                              rel="noreferrer"
                              className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-xl bg-green-600 hover:bg-green-700 text-white font-black text-xs transition-colors shadow-sm"
                            >
                              <MessageCircle className="w-3.5 h-3.5" />
                              <span>Chat</span>
                            </a>
                          </td>
                        </tr>
                      ))
                    )}
                  </tbody>
                </table>
              </div>
            </div>
          </div>
        )}

        {/* ============================================================== */}
        {/* TAB 2: BOOKINGS & DISPATCH (Upgraded Card Specification)       */}
        {/* ============================================================== */}
        {activeTab === "bookings" && (
          <div className="space-y-4 animate-fade-in">
            {/* Filters Bar */}
            <div className="bg-card p-3 sm:p-4 rounded-2xl border border-border flex flex-col md:flex-row gap-3 items-stretch md:items-center justify-between">
              {/* Search */}
              <div className="relative flex-1">
                <Search className="w-4 h-4 absolute left-3 top-1/2 -translate-y-1/2 text-muted-foreground" />
                <input
                  type="text"
                  placeholder="Filter by Booking ID, customer, route, or driver..."
                  value={bookingSearch}
                  onChange={(e) => setBookingSearch(e.target.value)}
                  className="w-full pl-9 pr-4 py-2 bg-background border border-border rounded-xl text-xs font-semibold focus:outline-none focus:ring-2 focus:ring-primary/40"
                />
              </div>

              <div className="flex items-center gap-1.5 shrink-0">
                <input
                  type="date"
                  title="Filter bookings by travel date"
                  value={bookingDateFilter}
                  onChange={(e) => setBookingDateFilter(e.target.value)}
                  className="px-2.5 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                />
                {bookingDateFilter && (
                  <button
                    type="button"
                    onClick={() => setBookingDateFilter("")}
                    className="px-2 py-2 text-[11px] font-bold text-muted-foreground hover:text-foreground border border-border rounded-xl"
                  >
                    Clear
                  </button>
                )}
              </div>

              {/* Status and Trip Mode Filter Chips */}
              <div className="flex items-center gap-1.5 overflow-x-auto no-scrollbar py-0.5">
                <div className="flex bg-muted p-0.5 rounded-xl">
                  {["all", "oneway", "round"].map((m) => (
                    <button
                      key={m}
                      onClick={() => setBookingTripTypeFilter(m)}
                      className={`text-[10px] sm:text-[11px] font-black px-2.5 py-1 rounded-lg uppercase tracking-wider transition-colors ${
                        bookingTripTypeFilter === m
                          ? "bg-card text-foreground shadow-sm"
                          : "text-muted-foreground hover:text-foreground"
                      }`}
                    >
                      {m === "all" ? "All Trips" : m === "round" ? "Round Trip" : "One-Way"}
                    </button>
                  ))}
                </div>

                {["all", "pending", "quotation_sent", "confirmed", "driver_assigned", "in_progress", "completed", "cancelled"].map(
                  (st) => (
                    <button
                      key={st}
                      onClick={() => setBookingStatusFilter(st)}
                      className={`text-[10px] sm:text-[11px] font-bold px-2.5 py-1.5 rounded-lg uppercase tracking-wider whitespace-nowrap transition-colors ${
                        bookingStatusFilter === st
                          ? "bg-primary text-primary-foreground font-black"
                          : "bg-muted text-muted-foreground hover:text-foreground"
                      }`}
                    >
                      {st.replace("_", " ")}
                    </button>
                  )
                )}

                <select
                  value={bookingSourceFilter}
                  onChange={(e) => setBookingSourceFilter(e.target.value)}
                  className="bg-muted border border-border rounded-xl px-2.5 py-1.5 text-[11px] font-bold text-foreground shrink-0"
                >
                  {SOURCE_OPTIONS.map((opt) => (
                    <option key={opt.value} value={opt.value}>{opt.label}</option>
                  ))}
                </select>

                <button
                  type="button"
                  onClick={() => setPartnerModalOpen(true)}
                  className="bg-primary hover:bg-primary/95 text-primary-foreground font-black px-3 py-1.5 rounded-xl text-[11px] flex items-center gap-1.5 shadow-sm whitespace-nowrap shrink-0"
                >
                  <ClipboardPaste className="w-3.5 h-3.5" />
                  <span>Import Partner Ride</span>
                </button>

                <button
                  onClick={loadBookings}
                  disabled={loadingBookings}
                  className="p-2 rounded-xl bg-muted text-muted-foreground hover:text-foreground ml-1"
                  title="Refresh"
                >
                  <RefreshCw className={`w-3.5 h-3.5 ${loadingBookings ? "animate-spin" : ""}`} />
                </button>
              </div>
            </div>

            {/* Grid of Upgraded Booking Cards */}
            <div className="grid md:grid-cols-2 lg:grid-cols-3 gap-4">
              {loadingBookings ? (
                <div className="col-span-full p-12 text-center text-muted-foreground">
                  <RefreshCw className="w-6 h-6 animate-spin mx-auto mb-2 text-primary" />
                  <p className="font-bold text-sm">Loading dispatch bookings...</p>
                </div>
              ) : filteredBookings.length === 0 ? (
                <div className="col-span-full p-12 text-center text-muted-foreground font-bold bg-card border border-border rounded-2xl">
                  No booking vouchers found matching your filter criteria.
                </div>
              ) : (
                filteredBookings.map((b) => (
                  <div
                    key={b.id}
                    className="bg-card border border-border rounded-2xl p-4 sm:p-5 shadow-card hover:shadow-md transition-shadow flex flex-col justify-between"
                  >
                    <div>
                      {/* 1. Header: Booking ID, Trip Type badge, Source badge, Status badge */}
                      <div className="flex items-center justify-between gap-2 mb-3">
                        <div className="flex items-center gap-1.5 flex-wrap">
                          <span className="text-xs font-black text-primary bg-primary/10 px-2.5 py-1 rounded-lg">
                            {b.bookingId}
                          </span>
                          <span
                            className={`text-[10px] font-black uppercase tracking-wider px-2 py-0.5 rounded-full ${
                              b.tripType === "round"
                                ? "bg-purple-500/10 text-purple-600 dark:text-purple-400 border border-purple-500/20"
                                : "bg-blue-500/10 text-blue-600 dark:text-blue-400 border border-blue-500/20"
                            }`}
                          >
                            {b.tripType === "round" ? "Round Trip" : "One-Way"}
                          </span>
                          {b.source && b.source !== "website" && (
                            <span className={`text-[10px] font-black uppercase px-2 py-0.5 rounded-full ${getSourceBadgeMeta(b.source).cls}`}>
                              {getSourceBadgeMeta(b.source).label}
                              {b.externalBookingRef ? ` • ${b.externalBookingRef}` : ""}
                            </span>
                          )}
                        </div>

                        <span
                          className={`text-[10px] font-black uppercase px-2.5 py-0.5 rounded-full ${
                            b.status === "completed"
                              ? "bg-green-500/10 text-green-600 border border-green-500/20"
                              : b.status === "driver_assigned"
                              ? "bg-blue-500/10 text-blue-600 border border-blue-500/20"
                              : b.status === "in_progress"
                              ? "bg-indigo-500/10 text-indigo-600 border border-indigo-500/20"
                              : b.status === "cancelled"
                              ? "bg-destructive/10 text-destructive border border-destructive/20"
                              : "bg-amber-500/10 text-amber-600 border border-amber-500/20"
                          }`}
                        >
                          {b.status.replace("_", " ")}
                        </span>
                      </div>

                      {/* 2. Customer Name & Phone */}
                      <div className="flex items-baseline justify-between mb-2">
                        <h3 className="font-black text-base text-foreground truncate">{b.customerName}</h3>
                        <a
                          href={`tel:${b.customerPhone}`}
                          className="text-xs text-muted-foreground hover:text-primary font-bold flex items-center gap-1"
                        >
                          <Phone className="w-3 h-3 text-primary" />
                          <span>{b.customerPhone}</span>
                        </a>
                      </div>

                      {/* 3. Route & Date Box */}
                      <div className="py-2.5 px-3 bg-muted/60 rounded-xl text-xs space-y-1.5 border border-border/50">
                        <div className="flex items-center gap-1.5 font-black text-foreground">
                          <MapPin className="w-3.5 h-3.5 text-primary shrink-0" />
                          <span className="truncate">{b.pickup}</span>
                          <span className="text-primary font-black">➔</span>
                          <span className="truncate">{b.drop}</span>
                        </div>
                        <div className="flex items-center justify-between text-[11px] text-muted-foreground font-semibold pt-0.5">
                          <span className="flex items-center gap-1">
                            <Calendar className="w-3 h-3" />
                            <span>{b.travelDate} at {b.preferredTime}</span>
                          </span>
                          <span className="uppercase font-bold text-foreground bg-background px-1.5 py-0.5 rounded border border-border">
                            {b.vehicleType}
                          </span>
                        </div>
                        {b.tripType === "round" && (
                          <div className="text-[10px] text-purple-600 dark:text-purple-400 font-bold flex items-center gap-1 pt-0.5 border-t border-border/40">
                            <span>🔄 Return: {b.drop} ➔ {b.pickup}</span>
                          </div>
                        )}
                      </div>

                      {/* 4. Driver Assignment & Fare Summary */}
                      <div className="mt-3 pt-3 border-t border-border space-y-1.5 text-xs">
                        <div className="flex justify-between items-center">
                          <span className="text-muted-foreground">Driver Assigned:</span>
                          <span className="font-bold text-foreground">
                            {b.driverName ? (
                              <span className="text-foreground font-black">{b.driverName}</span>
                            ) : (
                              <span className="text-amber-500 font-normal">Not assigned</span>
                            )}
                          </span>
                        </div>
                        {b.driverPhone && (
                          <div className="flex justify-between items-center">
                            <span className="text-muted-foreground">Driver Phone:</span>
                            <a href={`tel:${b.driverPhone}`} className="font-bold text-primary hover:underline">
                              {b.driverPhone}
                            </a>
                          </div>
                        )}
                        {b.vehicleNumber && (
                          <div className="flex justify-between items-center">
                            <span className="text-muted-foreground">Vehicle Reg:</span>
                            <span className="font-bold uppercase tracking-wider text-foreground">{b.vehicleNumber}</span>
                          </div>
                        )}

                        {b.cancellationReason && (
                          <div className="p-2 rounded-lg bg-destructive/10 text-destructive text-[11px] font-semibold border border-destructive/20">
                            <span className="font-bold">Cancellation:</span> {b.cancellationReason}
                          </div>
                        )}

                        {/* Itemized Charges Strip */}
                        <div className="flex flex-wrap gap-1.5 pt-1 text-[10px] font-bold">
                          <span className="px-2 py-0.5 rounded bg-muted text-foreground">
                            Base: {formatInr(b.baseFare)}
                          </span>
                          <span className="px-2 py-0.5 rounded bg-muted text-foreground">
                            Allowance: {formatInr(b.driverAllowance)}
                          </span>
                          {roundVal(b.tollCharges) > 0 && (
                            <span className="px-2 py-0.5 rounded bg-amber-500/10 text-amber-700 dark:text-amber-400">
                              Toll: {formatInr(b.tollCharges)}
                            </span>
                          )}
                          {roundVal(b.otherCharges) > 0 && (
                            <span
                              className="px-2 py-0.5 rounded bg-purple-500/10 text-purple-700 dark:text-purple-400"
                              title={b.otherChargesNote || "Other charges"}
                            >
                              Other: {formatInr(b.otherCharges)}
                            </span>
                          )}
                        </div>

                        {/* Fare Breakdown Row */}
                        <div className="flex justify-between items-center pt-2 border-t border-border/60">
                          <div>
                            <span className="text-[10px] uppercase font-bold text-muted-foreground block">Trip Fare</span>
                            <span className="font-black text-primary text-base">{formatInr(b.actualFare)}</span>
                          </div>
                          {roundVal(b.advancePaid) > 0 && (
                            <div className="text-right">
                              <span className="text-[10px] uppercase font-bold text-muted-foreground block">Advance</span>
                              <span className="font-bold text-green-600 text-xs">{formatInr(b.advancePaid)}</span>
                            </div>
                          )}
                          <div className="text-right">
                            <span className="text-[10px] uppercase font-bold text-muted-foreground block">Balance</span>
                            <span className="font-black text-foreground text-sm">{formatInr(b.balanceAmount)}</span>
                          </div>
                        </div>
                      </div>
                    </div>

                    {/* 5. Action Buttons Bar */}
                    <div className="mt-4 pt-3 flex items-center gap-2">
                      {b.status === "completed" || b.status === "cancelled" ? (
                        <button
                          onClick={() => handleOpenEditModal(b)}
                          className="flex-1 min-h-[40px] py-2 px-3 rounded-xl border border-border bg-muted/60 hover:bg-muted text-foreground font-bold text-xs flex items-center justify-center gap-1.5 transition-colors"
                        >
                          <FileCheck className="w-3.5 h-3.5 text-primary" />
                          <span>{b.status === "completed" ? "Completed • View Summary" : "Cancelled • View Details"}</span>
                        </button>
                      ) : (
                        <>
                          <button
                            onClick={() => handleOpenEditModal(b)}
                            className="flex-1 min-h-[40px] py-2 px-3 rounded-xl bg-primary hover:bg-primary/95 text-primary-foreground font-bold text-xs flex items-center justify-center gap-1.5 transition-colors shadow-sm"
                          >
                            <Edit3 className="w-3.5 h-3.5" />
                            <span>Assign Driver / Edit</span>
                          </button>

                          {b.driverPhone && (
                            <button
                              type="button"
                              onClick={() => handleSendDriverWhatsApp(b)}
                              className="min-h-[40px] px-3 py-2 rounded-xl bg-blue-600 hover:bg-blue-700 text-white font-bold text-xs flex items-center justify-center gap-1.5 transition-colors shadow-sm"
                              title="Send Duty Assignment to Driver on WhatsApp"
                            >
                              <Car className="w-3.5 h-3.5" />
                              <span className="hidden sm:inline">Driver</span>
                            </button>
                          )}
                        </>
                      )}

                      <button
                        type="button"
                        onClick={() => handleSendCustomerWhatsApp(b)}
                        className="min-h-[40px] px-3 py-2 rounded-xl bg-green-600 hover:bg-green-700 text-white font-bold text-xs flex items-center justify-center gap-1.5 transition-colors shadow-sm"
                        title={b.status === "completed" ? "Send Receipt to Customer on WhatsApp" : "Send Voucher to Customer on WhatsApp"}
                      >
                        <MessageCircle className="w-3.5 h-3.5" />
                        <span className="hidden sm:inline">Customer</span>
                      </button>
                    </div>
                  </div>
                ))
              )}
            </div>
          </div>
        )}

        {/* ============================================================== */}
        {/* TAB 3: DRIVER MANAGEMENT                                       */}
        {/* ============================================================== */}
        {activeTab === "drivers" && (
          <div className="space-y-4 animate-fade-in">
            {/* Top Bar: Search, Status Filter & Add Driver */}
            <div className="bg-card p-3 sm:p-4 rounded-2xl border border-border flex flex-col sm:flex-row gap-3 items-stretch sm:items-center justify-between">
              <div className="flex items-center gap-2 flex-1">
                <div className="relative flex-1">
                  <Search className="w-4 h-4 absolute left-3 top-1/2 -translate-y-1/2 text-muted-foreground" />
                  <input
                    type="text"
                    placeholder="Search driver by name, phone, or license..."
                    value={driverSearch}
                    onChange={(e) => setDriverSearch(e.target.value)}
                    className="w-full pl-9 pr-4 py-2 bg-background border border-border rounded-xl text-xs font-semibold focus:outline-none focus:ring-2 focus:ring-primary/40"
                  />
                </div>
                {/* Filter */}
                <select
                  value={driverStatusFilter}
                  onChange={(e) => setDriverStatusFilter(e.target.value)}
                  className="bg-background border border-border rounded-xl px-3 py-2 text-xs font-bold focus:outline-none"
                >
                  <option value="all">All Status</option>
                  <option value="active">Active & Available</option>
                  <option value="on_duty">On Duty</option>
                  <option value="pending">Pending Approval</option>
                  <option value="suspended">Suspended</option>
                </select>
              </div>

              <button
                onClick={openCreateDriverModal}
                className="bg-primary hover:bg-primary/95 text-primary-foreground font-black px-4 py-2.5 rounded-xl text-xs flex items-center justify-center gap-1.5 shadow-sm transition-all"
              >
                <Plus className="w-4 h-4" />
                <span>Register Driver</span>
              </button>
            </div>

            {/* Drivers Grid */}
            <div className="grid md:grid-cols-2 lg:grid-cols-3 gap-4">
              {loadingDrivers ? (
                <div className="col-span-full p-12 text-center text-muted-foreground">
                  <RefreshCw className="w-6 h-6 animate-spin mx-auto mb-2 text-primary" />
                  <p className="font-bold text-sm">Loading registered drivers...</p>
                </div>
              ) : drivers.length === 0 ? (
                <div className="col-span-full p-12 text-center text-muted-foreground font-bold bg-card border border-border rounded-2xl">
                  No registered drivers found. Click "Register Driver" to onboard your first driver.
                </div>
              ) : (
                drivers
                  .filter((d) => {
                    if (driverStatusFilter !== "all" && d.status !== driverStatusFilter) return false;
                    if (driverSearch.trim() !== "") {
                      const q = driverSearch.toLowerCase();
                      return (
                        d.name?.toLowerCase().includes(q) ||
                        d.phone?.toLowerCase().includes(q) ||
                        d.licenseNumber?.toLowerCase().includes(q)
                      );
                    }
                    return true;
                  })
                  .map((d) => (
                    <div
                      key={d.id}
                      className="bg-card border border-border rounded-2xl p-4 sm:p-5 shadow-card hover:shadow-md transition-shadow flex flex-col justify-between"
                    >
                      <div>
                        {/* Header: Driver Name, Rating & Status */}
                        <div className="flex items-center justify-between gap-2 mb-2">
                          <div>
                            <h3 className="font-black text-base text-foreground">{d.name}</h3>
                            <p className="text-xs text-muted-foreground font-semibold flex items-center gap-1 mt-0.5">
                              <Phone className="w-3 h-3 text-primary" />
                              <span>{d.phone}</span>
                            </p>
                          </div>

                          <div className="flex items-center gap-1 bg-amber-500/10 text-amber-600 px-2 py-0.5 rounded-lg text-xs font-black">
                            <Star className="w-3.5 h-3.5 fill-amber-500 text-amber-500" />
                            <span>{d.rating || "4.9"}</span>
                          </div>
                        </div>

                        {/* Driver details */}
                        <div className="my-3 py-2.5 px-3 bg-muted/60 rounded-xl text-xs space-y-1.5 border border-border/50">
                          <div className="flex justify-between">
                            <span className="text-muted-foreground">License No:</span>
                            <span className="font-bold text-foreground font-mono">{d.licenseNumber || "Verified"}</span>
                          </div>
                          <div className="flex justify-between">
                            <span className="text-muted-foreground">Assigned Cab:</span>
                            <span className="font-bold text-foreground">
                              {d.vehicleModel || "Standard Sedan"} {d.vehicleNumber ? `(${d.vehicleNumber})` : ""}
                            </span>
                          </div>
                          <div className="flex justify-between">
                            <span className="text-muted-foreground">Trips Completed:</span>
                            <span className="font-black text-primary">{d.totalTrips || 0} journeys</span>
                          </div>
                          {d.aiVerificationStatus && d.aiVerificationStatus !== "not_run" && (
                            <div className="flex justify-between pt-1 border-t border-border/40">
                              <span className="text-muted-foreground flex items-center gap-1">
                                <Sparkles className="w-3 h-3 text-primary" />
                                <span>AI Check:</span>
                              </span>
                              <span
                                className={`font-black ${
                                  d.aiVerificationStatus === "verified"
                                    ? "text-green-600"
                                    : d.aiVerificationStatus === "flagged"
                                    ? "text-amber-600"
                                    : "text-destructive"
                                }`}
                              >
                                {d.aiVerificationStatus.toUpperCase()}
                                {d.aiVerificationScore != null ? ` (${d.aiVerificationScore}%)` : ""}
                              </span>
                            </div>
                          )}
                        </div>

                        {/* Documents & Verification status */}
                        <div className="flex items-center justify-between pt-2 border-t border-border/60 text-xs">
                          <button
                            type="button"
                            onClick={() => openReviewDriverModal(d)}
                            className="inline-flex items-center gap-1 text-[11px] font-bold text-primary hover:underline"
                          >
                            <FileText className="w-3.5 h-3.5" />
                            <span>Inspect KYC Documents</span>
                          </button>

                          <button
                            onClick={() => handleToggleDriverDocApproval(d.id, d.documentsApproved)}
                            className={`inline-flex items-center gap-1 px-2.5 py-1 rounded-full text-[10px] font-black transition-colors ${
                              d.documentsApproved
                                ? "bg-green-500/10 text-green-600 hover:bg-green-500/20"
                                : "bg-amber-500/10 text-amber-600 hover:bg-amber-500/20"
                            }`}
                          >
                            <FileCheck className="w-3 h-3" />
                            <span>{d.documentsApproved ? "Approved ✅" : "Review Needed ⏳"}</span>
                          </button>
                          {d.complianceStatus && d.complianceStatus !== "ok" && (
                            <span
                              className={`inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-[10px] font-black ${
                                d.complianceStatus === "expired"
                                  ? "bg-red-500/15 text-red-700"
                                  : "bg-amber-500/15 text-amber-700"
                              }`}
                            >
                              {d.complianceStatus === "expired" ? "Doc Expired" : "Expiring Soon"}
                            </span>
                          )}
                        </div>
                      </div>

                      {/* Status Toggle & Full CRUD Actions */}
                      <div className="mt-4 pt-3 flex flex-wrap items-center gap-1.5 border-t border-border">
                        <select
                          value={d.status}
                          onChange={(e) => handleUpdateDriverStatus(d.id, e.target.value)}
                          className="flex-1 min-w-[110px] bg-background border border-border rounded-xl px-2.5 py-2 text-xs font-bold focus:outline-none"
                        >
                          <option value="active">🟢 Active</option>
                          <option value="on_duty">🔵 On Duty</option>
                          <option value="pending">🟡 Pending</option>
                          <option value="suspended">🔴 Suspended</option>
                        </select>

                        <button
                          type="button"
                          onClick={() => openEditDriverModal(d)}
                          className="p-2 rounded-xl bg-primary/10 hover:bg-primary/20 text-primary transition-colors"
                          title="Edit Driver & Change Password"
                        >
                          <Edit3 className="w-4 h-4" />
                        </button>

                        <button
                          type="button"
                          onClick={() => handleDeleteDriver(d)}
                          className="p-2 rounded-xl bg-destructive/10 hover:bg-destructive/20 text-destructive transition-colors"
                          title="Delete Driver"
                        >
                          <Trash2 className="w-4 h-4" />
                        </button>

                        <a
                          href={`tel:${d.phone}`}
                          className="p-2 rounded-xl border border-border hover:bg-muted text-muted-foreground hover:text-primary transition-colors"
                          title="Call Driver"
                        >
                          <Phone className="w-4 h-4" />
                        </a>

                        <a
                          href={`https://wa.me/${cleanPhoneForWhatsApp(d.phone)}?text=${encodeURIComponent(
                            `Hello ${d.name}, Pondy Tours dispatch coordination update:`
                          )}`}
                          target="_blank"
                          rel="noreferrer"
                          className="p-2 rounded-xl bg-green-600 hover:bg-green-700 text-white transition-colors"
                          title="WhatsApp Driver"
                        >
                          <MessageCircle className="w-4 h-4" />
                        </a>
                      </div>
                    </div>
                  ))
              )}
            </div>
          </div>
        )}

        {/* ============================================================== */}
        {/* TAB 4: VEHICLE MANAGEMENT                                      */}
        {/* ============================================================== */}
        {activeTab === "vehicles" && (
          <div className="space-y-4 animate-fade-in">
            {/* Fleet Document Expiry Alert Banner */}
            {(fleetExpirySummary.expiredCount > 0 || fleetExpirySummary.expiringSoonCount > 0) && (
              <div
                className={`rounded-2xl p-4 border flex flex-col sm:flex-row sm:items-center justify-between gap-3 ${
                  fleetExpirySummary.expiredCount > 0
                    ? "bg-destructive/10 border-destructive/30 text-destructive"
                    : "bg-amber-500/10 border-amber-500/30 text-amber-700 dark:text-amber-400"
                }`}
              >
                <div className="flex items-start gap-2.5">
                  <AlertTriangle className="w-5 h-5 shrink-0 mt-0.5" />
                  <div>
                    <p className="text-xs font-black uppercase tracking-wider">
                      Fleet Compliance Alert
                    </p>
                    <p className="text-xs font-bold mt-0.5">
                      {fleetExpirySummary.expiredCount > 0 && `${fleetExpirySummary.expiredCount} vehicle(s) have EXPIRED documents. `}
                      {fleetExpirySummary.expiringSoonCount > 0 && `${fleetExpirySummary.expiringSoonCount} vehicle(s) expiring within 30 days.`}
                    </p>
                  </div>
                </div>
                <span className="text-[11px] font-black uppercase px-3 py-1 rounded-xl bg-background/80 border border-border text-foreground shrink-0">
                  Update Expiry Dates Before Dispatch
                </span>
              </div>
            )}

            {/* Top Bar */}
            <div className="bg-card p-3 sm:p-4 rounded-2xl border border-border flex flex-col sm:flex-row gap-3 items-stretch sm:items-center justify-between">
              <div className="flex items-center gap-2 overflow-x-auto no-scrollbar">
                <span className="text-xs font-black uppercase text-muted-foreground">Category:</span>
                {["all", "sedan", "muv", "innova", "crysta"].map((cat) => (
                  <button
                    key={cat}
                    onClick={() => setVehicleCategoryFilter(cat)}
                    className={`text-[11px] font-bold px-3 py-1.5 rounded-lg uppercase tracking-wider whitespace-nowrap transition-colors ${
                      vehicleCategoryFilter === cat
                        ? "bg-primary text-primary-foreground font-black"
                        : "bg-muted text-muted-foreground hover:text-foreground"
                    }`}
                  >
                    {cat === "all" ? "All Fleet" : cat.toUpperCase()}
                  </button>
                ))}
              </div>

              <button
                onClick={openAddVehicleModal}
                className="bg-primary hover:bg-primary/95 text-primary-foreground font-black px-4 py-2.5 rounded-xl text-xs flex items-center justify-center gap-1.5 shadow-sm transition-all"
              >
                <Plus className="w-4 h-4" />
                <span>Add Vehicle</span>
              </button>
            </div>

            {/* Vehicles Grid */}
            <div className="grid md:grid-cols-2 lg:grid-cols-3 gap-4">
              {loadingVehicles ? (
                <div className="col-span-full p-12 text-center text-muted-foreground">
                  <RefreshCw className="w-6 h-6 animate-spin mx-auto mb-2 text-primary" />
                  <p className="font-bold text-sm">Loading fleet vehicles...</p>
                </div>
              ) : vehicles.length === 0 ? (
                <div className="col-span-full p-12 text-center text-muted-foreground font-bold bg-card border border-border rounded-2xl">
                  No fleet vehicles found. Click "Add Vehicle" to register your cars.
                </div>
              ) : (
                vehicles
                  .filter((v) => {
                    if (vehicleCategoryFilter !== "all" && v.category !== vehicleCategoryFilter) return false;
                    return true;
                  })
                  .map((v) => (
                    <div
                      key={v.id}
                      className="bg-card border border-border rounded-2xl p-4 sm:p-5 shadow-card hover:shadow-md transition-shadow flex flex-col justify-between"
                    >
                      <div>
                        {/* Category & Status */}
                        <div className="flex items-center justify-between gap-2 mb-2">
                          <span className="text-[10px] font-black uppercase tracking-wider px-2.5 py-0.5 rounded-full bg-primary/10 text-primary border border-primary/20">
                            {v.category?.toUpperCase() || "CAB"}
                          </span>
                          <span
                            className={`text-[10px] font-black uppercase px-2 py-0.5 rounded-full ${
                              v.status === "active"
                                ? "bg-green-500/10 text-green-600"
                                : v.status === "maintenance"
                                ? "bg-amber-500/10 text-amber-600"
                                : "bg-muted text-muted-foreground"
                            }`}
                          >
                            {v.status}
                          </span>
                        </div>

                        {/* Model & Registration */}
                        <h3 className="font-black text-base text-foreground">{v.modelName}</h3>
                        <p className="text-xs font-mono font-bold tracking-wider text-primary mt-0.5">
                          {v.registrationNumber}
                        </p>

                        {/* Vehicle Document Expiry Details */}
                        <div className="my-3 py-2.5 px-3 bg-muted/60 rounded-xl text-xs space-y-1.5 border border-border/50">
                          <div className="flex justify-between items-center pb-1 border-b border-border/40">
                            <span className="text-muted-foreground font-semibold">Compliance:</span>
                            <span
                              className={`text-[10px] font-black uppercase px-2 py-0.5 rounded-full ${
                                v.complianceStatus === "expired"
                                  ? "bg-destructive/15 text-destructive"
                                  : v.complianceStatus === "expiring_soon"
                                  ? "bg-amber-500/15 text-amber-600"
                                  : v.complianceStatus === "compliant"
                                  ? "bg-green-500/15 text-green-600"
                                  : "bg-muted text-muted-foreground"
                              }`}
                            >
                              {v.complianceSummary || "Valid"}
                            </span>
                          </div>
                          <div className="flex justify-between items-center">
                            <span className="text-muted-foreground">Driver:</span>
                            <span className="font-bold text-foreground">
                              {v.assignedDriver || "Unassigned"}
                            </span>
                          </div>
                          <div className="flex justify-between items-center">
                            <span className="text-muted-foreground">Insurance / FC:</span>
                            <span className="font-bold text-foreground">
                              {v.insuranceExpiry || "—"} / {v.fitnessExpiry || "—"}
                            </span>
                          </div>
                          <div className="flex justify-between items-center">
                            <span className="text-muted-foreground">RC / Permit / PUC:</span>
                            <span className="font-bold text-foreground text-[11px]">
                              {v.rcExpiry || "—"} • {v.permitExpiry || "—"} • {v.pucExpiry || "—"}
                            </span>
                          </div>
                        </div>
                      </div>

                      {/* Status Toggle & Edit Dates */}
                      <div className="mt-2 pt-3 border-t border-border flex items-center justify-between gap-2">
                        <button
                          type="button"
                          onClick={() => openEditVehicleModal(v)}
                          className="inline-flex items-center gap-1 px-2.5 py-1.5 rounded-xl bg-primary/10 hover:bg-primary/20 text-primary text-xs font-black transition-colors"
                        >
                          <Edit3 className="w-3.5 h-3.5" />
                          <span>Edit Docs</span>
                        </button>
                        <select
                          value={v.status}
                          onChange={(e) => handleUpdateVehicleStatus(v.id, e.target.value)}
                          className="bg-background border border-border rounded-xl px-2.5 py-1.5 text-xs font-bold focus:outline-none"
                        >
                          <option value="active">🟢 Active</option>
                          <option value="maintenance">🟡 Maintenance</option>
                          <option value="inactive">🔴 Inactive</option>
                        </select>
                      </div>
                    </div>
                  ))
              )}
            </div>
          </div>
        )}

        {/* ============================================================== */}
        {/* TAB 5: VEHICLE PRICING MATRIX                                  */}
        {/* ============================================================== */}
        {activeTab === "pricing" && (
          <div className="space-y-4 animate-fade-in">
            <div className="flex flex-col sm:flex-row items-start sm:items-center justify-between bg-card p-4 rounded-2xl border border-border gap-3">
              <div>
                <h2 className="text-base font-black text-foreground">Live Vehicle Pricing Matrix</h2>
                <p className="text-xs text-muted-foreground">
                  Update per-km rates for one-way drops, round trips, and driver allowances in real time.
                </p>
              </div>

              <button
                onClick={handleSavePricing}
                disabled={savingPricing}
                className="bg-primary hover:bg-primary/95 text-primary-foreground font-black px-4 py-2.5 rounded-xl shadow-sm flex items-center gap-2 text-xs transition-all disabled:opacity-50"
              >
                {savingPricing ? (
                  <RefreshCw className="w-4 h-4 animate-spin" />
                ) : (
                  <Save className="w-4 h-4" />
                )}
                <span>Save Live Rates</span>
              </button>
            </div>

            <div className="grid md:grid-cols-2 lg:grid-cols-4 gap-4">
              {pricingList.map((v, idx) => (
                <div key={v.code} className="bg-card border border-border rounded-2xl p-5 shadow-card space-y-3.5">
                  <div className="flex items-center justify-between pb-2 border-b border-border">
                    <h3 className="font-black text-foreground text-sm uppercase">{v.name}</h3>
                    <label className="inline-flex items-center gap-1.5 text-xs font-bold text-muted-foreground cursor-pointer">
                      <input
                        type="checkbox"
                        checked={v.isActive}
                        onChange={(e) => handlePricingFieldChange(idx, "isActive", e.target.checked)}
                        className="rounded text-primary focus:ring-primary w-3.5 h-3.5"
                      />
                      <span>Active</span>
                    </label>
                  </div>

                  <div>
                    <label className="block text-[11px] font-bold text-muted-foreground uppercase mb-1">
                      One-Way Rate (₹ / km)
                    </label>
                    <input
                      type="number"
                      step="0.5"
                      value={v.onewayRate}
                      onChange={(e) => handlePricingFieldChange(idx, "onewayRate", parseFloat(e.target.value) || 0)}
                      className="w-full px-3 py-2 bg-background border border-border rounded-xl text-foreground font-bold text-sm focus:outline-none focus:ring-2 focus:ring-primary/40"
                    />
                  </div>

                  <div>
                    <label className="block text-[11px] font-bold text-muted-foreground uppercase mb-1">
                      Round-Trip Rate (₹ / km)
                    </label>
                    <input
                      type="number"
                      step="0.5"
                      value={v.roundtripRate}
                      onChange={(e) => handlePricingFieldChange(idx, "roundtripRate", parseFloat(e.target.value) || 0)}
                      className="w-full px-3 py-2 bg-background border border-border rounded-xl text-foreground font-bold text-sm focus:outline-none focus:ring-2 focus:ring-primary/40"
                    />
                  </div>

                  <div className="grid grid-cols-2 gap-2">
                    <div>
                      <label className="block text-[10px] font-bold text-muted-foreground uppercase mb-1">
                        Min One-Way
                      </label>
                      <input
                        type="number"
                        value={v.minOnewayKm}
                        onChange={(e) => handlePricingFieldChange(idx, "minOnewayKm", parseInt(e.target.value) || 130)}
                        className="w-full px-2.5 py-1.5 bg-background border border-border rounded-xl text-foreground font-bold text-xs"
                      />
                    </div>
                    <div>
                      <label className="block text-[10px] font-bold text-muted-foreground uppercase mb-1">
                        Min Round
                      </label>
                      <input
                        type="number"
                        value={v.minRoundtripKm}
                        onChange={(e) => handlePricingFieldChange(idx, "minRoundtripKm", parseInt(e.target.value) || 250)}
                        className="w-full px-2.5 py-1.5 bg-background border border-border rounded-xl text-foreground font-bold text-xs"
                      />
                    </div>
                  </div>

                  <div>
                    <label className="block text-[11px] font-bold text-muted-foreground uppercase mb-1">
                      Driver Allowance (₹)
                    </label>
                    <input
                      type="number"
                      value={v.driverAllowance}
                      onChange={(e) => handlePricingFieldChange(idx, "driverAllowance", parseFloat(e.target.value) || 400)}
                      className="w-full px-3 py-2 bg-background border border-border rounded-xl text-foreground font-bold text-sm focus:outline-none focus:ring-2 focus:ring-primary/40"
                    />
                  </div>

                  {/* Extended Pricing Rules (Protected: future trips only) */}
                  <div className="pt-2 border-t border-border/60 space-y-2">
                    <p className="text-[10px] font-black uppercase text-muted-foreground">
                      Extended Add-On Rules (₹)
                    </p>
                    <div className="grid grid-cols-2 gap-2">
                      <div>
                        <label className="block text-[10px] font-bold text-muted-foreground mb-0.5">Default Toll</label>
                        <input
                          type="number"
                          value={v.defaultToll ?? 0}
                          onChange={(e) => handlePricingFieldChange(idx, "defaultToll", parseFloat(e.target.value) || 0)}
                          className="w-full px-2 py-1.5 bg-background border border-border rounded-lg text-foreground font-bold text-xs"
                        />
                      </div>
                      <div>
                        <label className="block text-[10px] font-bold text-muted-foreground mb-0.5">Parking Fee</label>
                        <input
                          type="number"
                          value={v.defaultParking ?? 0}
                          onChange={(e) => handlePricingFieldChange(idx, "defaultParking", parseFloat(e.target.value) || 0)}
                          className="w-full px-2 py-1.5 bg-background border border-border rounded-lg text-foreground font-bold text-xs"
                        />
                      </div>
                      <div>
                        <label className="block text-[10px] font-bold text-muted-foreground mb-0.5">State Permit</label>
                        <input
                          type="number"
                          value={v.defaultPermit ?? 0}
                          onChange={(e) => handlePricingFieldChange(idx, "defaultPermit", parseFloat(e.target.value) || 0)}
                          className="w-full px-2 py-1.5 bg-background border border-border rounded-lg text-foreground font-bold text-xs"
                        />
                      </div>
                      <div>
                        <label className="block text-[10px] font-bold text-muted-foreground mb-0.5">Hill Surcharge</label>
                        <input
                          type="number"
                          value={v.hillStationSurcharge ?? 0}
                          onChange={(e) => handlePricingFieldChange(idx, "hillStationSurcharge", parseFloat(e.target.value) || 0)}
                          className="w-full px-2 py-1.5 bg-background border border-border rounded-lg text-foreground font-bold text-xs"
                        />
                      </div>
                    </div>
                    <div>
                      <label className="block text-[10px] font-bold text-muted-foreground mb-0.5">Waiting Charge (₹ / hr)</label>
                      <input
                        type="number"
                        value={v.waitingChargePerHour ?? 0}
                        onChange={(e) => handlePricingFieldChange(idx, "waitingChargePerHour", parseFloat(e.target.value) || 0)}
                        className="w-full px-2 py-1.5 bg-background border border-border rounded-lg text-foreground font-bold text-xs"
                      />
                    </div>
                  </div>
                </div>
              ))}
            </div>
          </div>
        )}

        {/* ============================================================== */}
        {/* TAB 6: REPORTS & BUSINESS INTELLIGENCE                         */}
        {/* ============================================================== */}
        {activeTab === "reports" && (
          <div className="space-y-5 animate-fade-in">
            {/* Date Range, Source Filter & CSV Export Controls */}
            <div className="bg-card border border-border rounded-2xl p-4 shadow-card flex flex-col lg:flex-row lg:items-center justify-between gap-3">
              <div className="flex flex-wrap items-center gap-2">
                {[
                  { id: "all", label: "All Time" },
                  { id: "today", label: "Today" },
                  { id: "week", label: "This Week" },
                  { id: "month", label: "This Month" },
                ].map((p) => (
                  <button
                    key={p.id}
                    type="button"
                    onClick={() => handleApplyReportPreset(p.id)}
                    className={`px-3 py-1.5 rounded-lg text-xs font-black transition-colors ${
                      reportDatePreset === p.id
                        ? "bg-primary text-primary-foreground"
                        : "bg-muted text-muted-foreground hover:text-foreground"
                    }`}
                  >
                    {p.label}
                  </button>
                ))}

                <input
                  type="date"
                  value={reportStartDate}
                  onChange={(e) => {
                    setReportDatePreset("custom");
                    setReportStartDate(e.target.value);
                  }}
                  className="bg-background border border-border rounded-lg px-2.5 py-1.5 text-xs font-bold"
                />
                <span className="text-xs text-muted-foreground font-bold">to</span>
                <input
                  type="date"
                  value={reportEndDate}
                  onChange={(e) => {
                    setReportDatePreset("custom");
                    setReportEndDate(e.target.value);
                  }}
                  className="bg-background border border-border rounded-lg px-2.5 py-1.5 text-xs font-bold"
                />

                <select
                  value={reportSourceFilter}
                  onChange={(e) => {
                    const src = e.target.value;
                    setReportSourceFilter(src);
                    loadReports({ startDate: reportStartDate, endDate: reportEndDate, source: src });
                  }}
                  className="bg-background border border-border rounded-lg px-2.5 py-1.5 text-xs font-bold"
                >
                  {SOURCE_OPTIONS.map((opt) => (
                    <option key={opt.value} value={opt.value}>{opt.label}</option>
                  ))}
                </select>

                <button
                  type="button"
                  onClick={() => loadReports()}
                  disabled={loadingReports}
                  className="px-3 py-1.5 rounded-lg bg-primary/10 hover:bg-primary/20 text-primary text-xs font-black flex items-center gap-1"
                >
                  <RefreshCw className={`w-3.5 h-3.5 ${loadingReports ? "animate-spin" : ""}`} />
                  <span>Apply</span>
                </button>
              </div>

              <div className="flex flex-wrap items-center gap-2">
                <label className="inline-flex items-center gap-1.5 text-xs font-bold text-muted-foreground mr-2 cursor-pointer">
                  <input
                    type="checkbox"
                    checked={maskPiiCsv}
                    onChange={(e) => setMaskPiiCsv(e.target.checked)}
                    className="rounded border-border"
                  />
                  <span>Mask PII in CSV</span>
                </label>
                <button
                  type="button"
                  disabled={exportingCsv === "bookings"}
                  onClick={() => handleExportCsv("bookings")}
                  className="px-3.5 py-2 rounded-xl bg-emerald-600 hover:bg-emerald-700 text-white text-xs font-black flex items-center gap-1.5 shadow-sm"
                >
                  <Download className="w-3.5 h-3.5" />
                  <span>{exportingCsv === "bookings" ? "Exporting..." : "Export Bookings CSV"}</span>
                </button>
                <button
                  type="button"
                  disabled={exportingCsv === "drivers"}
                  onClick={() => handleExportCsv("drivers")}
                  className="px-3.5 py-2 rounded-xl bg-primary hover:bg-primary/95 text-primary-foreground text-xs font-black flex items-center gap-1.5 shadow-sm"
                >
                  <Wallet className="w-3.5 h-3.5" />
                  <span>{exportingCsv === "drivers" ? "Exporting..." : "Export Driver Ledger CSV"}</span>
                </button>
              </div>
            </div>

            {/* Reports Top Metrics */}
            <div className="grid grid-cols-2 md:grid-cols-4 gap-3 sm:gap-4">
              <div className="bg-card border border-border rounded-2xl p-4 shadow-card">
                <span className="text-xs font-bold text-muted-foreground uppercase">Gross Trip Revenue</span>
                <p className="text-2xl font-black text-primary mt-1">{formatInr(reportsData?.totalRevenue || 0)}</p>
                <p className="text-[11px] text-muted-foreground mt-0.5">
                  Base {formatInr(reportsData?.financialTotals?.baseFare || 0)} + Bata {formatInr(reportsData?.financialTotals?.driverAllowance || 0)}
                </p>
              </div>

              <div className="bg-card border border-border rounded-2xl p-4 shadow-card">
                <span className="text-xs font-bold text-muted-foreground uppercase">Toll & Other Add-Ons</span>
                <p className="text-2xl font-black text-foreground mt-1">
                  {formatInr((reportsData?.financialTotals?.tollCharges || 0) + (reportsData?.financialTotals?.otherCharges || 0))}
                </p>
                <p className="text-[11px] text-muted-foreground mt-0.5">
                  Toll {formatInr(reportsData?.financialTotals?.tollCharges || 0)} • Other {formatInr(reportsData?.financialTotals?.otherCharges || 0)}
                </p>
              </div>

              <div className="bg-card border border-border rounded-2xl p-4 shadow-card">
                <span className="text-xs font-bold text-muted-foreground uppercase">Balance Due (Cash/UPI)</span>
                <p className="text-2xl font-black text-amber-600 mt-1">{formatInr(reportsData?.financialTotals?.balanceAmount || 0)}</p>
                <p className="text-[11px] text-muted-foreground mt-0.5">
                  Advance Paid: {formatInr(reportsData?.financialTotals?.advancePaid || 0)}
                </p>
              </div>

              <div className="bg-card border border-border rounded-2xl p-4 shadow-card">
                <span className="text-xs font-bold text-muted-foreground uppercase">Completed Journeys</span>
                <p className="text-2xl font-black text-green-600 mt-1">{reportsData?.completedTrips || 0}</p>
                <p className="text-[11px] text-muted-foreground mt-0.5">
                  Conv {reportsData?.conversionRate || 0}% • Cancel {reportsData?.cancellationRate || 0}%
                </p>
              </div>
            </div>

            {/* Popular Routes and Vehicle Demand */}
            <div className="grid md:grid-cols-2 gap-4">
              {/* Top Routes */}
              <div className="bg-card border border-border rounded-2xl p-5 shadow-card">
                <h3 className="font-black text-sm uppercase text-foreground mb-3 flex items-center gap-2">
                  <MapPin className="w-4 h-4 text-primary" />
                  <span>Top Route Demand</span>
                </h3>
                <div className="space-y-2">
                  {reportsData?.topRoutes && reportsData.topRoutes.length > 0 ? (
                    reportsData.topRoutes.map((r, i) => (
                      <div key={i} className="flex items-center justify-between p-2.5 bg-muted/60 rounded-xl text-xs font-bold">
                        <span className="text-foreground">{r.route}</span>
                        <span className="px-2 py-0.5 rounded-full bg-primary/10 text-primary font-black">
                          {r.count} enquiries
                        </span>
                      </div>
                    ))
                  ) : (
                    <div className="p-2.5 bg-muted/60 rounded-xl text-xs font-bold flex justify-between">
                      <span>Pondicherry ➔ Chennai</span>
                      <span className="px-2 py-0.5 rounded-full bg-primary/10 text-primary font-black">High Demand</span>
                    </div>
                  )}
                </div>
              </div>

              {/* Vehicle Demand Distribution */}
              <div className="bg-card border border-border rounded-2xl p-5 shadow-card">
                <h3 className="font-black text-sm uppercase text-foreground mb-3 flex items-center gap-2">
                  <Car className="w-4 h-4 text-primary" />
                  <span>Fleet Demand Breakdown</span>
                </h3>
                <div className="space-y-3">
                  {[
                    { name: "Sedan (Dzire / Etios)", key: "sedan", color: "bg-blue-600" },
                    { name: "MUV (Ertiga)", key: "muv", color: "bg-amber-500" },
                    { name: "Innova 6+1", key: "innova", color: "bg-purple-600" },
                    { name: "Innova Crysta Luxury", key: "crysta", color: "bg-emerald-600" },
                  ].map((cat) => {
                    const count = reportsData?.vehicleDistribution?.[cat.key] || 0;
                    return (
                      <div key={cat.key} className="space-y-1">
                        <div className="flex justify-between text-xs font-bold">
                          <span className="text-muted-foreground">{cat.name}</span>
                          <span className="text-foreground">{count} bookings</span>
                        </div>
                        <div className="w-full h-2 bg-muted rounded-full overflow-hidden">
                          <div
                            className={`h-full ${cat.color} rounded-full`}
                            style={{ width: `${Math.min(100, Math.max(15, count * 20))}%` }}
                          />
                        </div>
                      </div>
                    );
                  })}
                </div>
              </div>
            </div>

            {/* Platform Source Breakdown (Website / MMT / Goibibo / B2B) */}
            {reportsData?.sourceBreakdown && reportsData.sourceBreakdown.length > 0 && (
              <div className="bg-card border border-border rounded-2xl p-5 shadow-card">
                <h3 className="font-black text-sm uppercase text-foreground mb-3 flex items-center gap-2">
                  <Layers className="w-4 h-4 text-primary" />
                  <span>Booking Volume by Source Platform</span>
                </h3>
                <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-6 gap-2.5">
                  {reportsData.sourceBreakdown.map((item) => {
                    const meta = getSourceBadgeMeta(item.source);
                    return (
                      <div key={item.source} className="p-3 rounded-xl bg-muted/50 border border-border">
                        <span className={`inline-block text-[10px] font-black uppercase px-2 py-0.5 rounded-full ${meta.cls}`}>
                          {meta.label}
                        </span>
                        <p className="text-lg font-black text-foreground mt-1.5">{item.count} trips</p>
                        <p className="text-[11px] font-bold text-primary">{formatInr(item.revenue)}</p>
                      </div>
                    );
                  })}
                </div>
              </div>
            )}

            {/* Driver Settlement Ledger (Itemized Base + Bata + Toll + Other + Balance) */}
            <div className="bg-card border border-border rounded-2xl p-5 shadow-card">
              <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2 mb-3">
                <h3 className="font-black text-sm uppercase text-foreground flex items-center gap-2">
                  <Wallet className="w-4 h-4 text-primary" />
                  <span>Driver Settlement Ledger (Accounts & Payouts)</span>
                </h3>
                <span className="text-[11px] font-bold text-muted-foreground">
                  Driver Expense = Bata + Toll + Other
                </span>
              </div>
              <div className="overflow-x-auto">
                <table className="w-full text-left text-xs">
                  <thead className="bg-muted text-muted-foreground uppercase text-[10px] font-black border-b border-border">
                    <tr>
                      <th className="p-3">Driver</th>
                      <th className="p-3">Trips (Done)</th>
                      <th className="p-3">Util %</th>
                      <th className="p-3">Base Fare</th>
                      <th className="p-3">Allowance (Bata)</th>
                      <th className="p-3">Toll</th>
                      <th className="p-3">Other</th>
                      <th className="p-3">Bata+Toll+Other</th>
                      <th className="p-3">Gross Total</th>
                      <th className="p-3">Balance Due</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-border">
                    {(reportsData?.driverLedger && reportsData.driverLedger.length > 0
                      ? reportsData.driverLedger
                      : (reportsData?.driverStats || [])
                    ).map((d, i) => (
                      <tr key={i} className="hover:bg-muted/40 transition-colors">
                        <td className="p-3">
                          <p className="font-bold text-foreground">{d.name}</p>
                          <p className="text-[11px] text-muted-foreground">{d.phone}</p>
                        </td>
                        <td className="p-3 font-black text-primary">
                          {d.trips || 0} <span className="text-muted-foreground font-semibold">({d.completedTrips || 0})</span>
                        </td>
                        <td className="p-3 font-bold text-emerald-700">
                          {d.utilizationRate ?? 0}%
                        </td>
                        <td className="p-3 font-bold text-foreground">{formatInr(d.baseFare || 0)}</td>
                        <td className="p-3 font-bold text-blue-600">{formatInr(d.driverAllowance || 0)}</td>
                        <td className="p-3 font-bold text-foreground">{formatInr(d.tollCharges || 0)}</td>
                        <td className="p-3 font-bold text-foreground">{formatInr(d.otherCharges || 0)}</td>
                        <td className="p-3 font-black text-indigo-600">
                          {formatInr(d.driverExpenseTotal || ((d.driverAllowance || 0) + (d.tollCharges || 0) + (d.otherCharges || 0)))}
                        </td>
                        <td className="p-3 font-black text-foreground">{formatInr(d.revenue || 0)}</td>
                        <td className="p-3 font-black text-amber-600">{formatInr(d.balanceAmount || 0)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </div>

            {Array.isArray(reportsData?.dailyTrends) && reportsData.dailyTrends.length > 0 && (
              <div className="bg-card border border-border rounded-2xl p-5 shadow-card">
                <h3 className="font-black text-sm uppercase text-foreground mb-3">
                  Daily Booking & Revenue Trend
                </h3>
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-xs">
                    <thead className="bg-muted text-muted-foreground uppercase text-[10px] font-black border-b border-border">
                      <tr>
                        <th className="p-2.5">Date</th>
                        <th className="p-2.5">Bookings</th>
                        <th className="p-2.5">Completed</th>
                        <th className="p-2.5">Revenue</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-border">
                      {reportsData.dailyTrends.map((t, idx) => (
                        <tr key={idx} className="hover:bg-muted/40">
                          <td className="p-2.5 font-bold text-foreground">{t.date}</td>
                          <td className="p-2.5 font-semibold">{t.bookings || 0}</td>
                          <td className="p-2.5 font-semibold text-green-700">{t.completed || 0}</td>
                          <td className="p-2.5 font-black text-primary">{formatInr(t.revenue || 0)}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              </div>
            )}
          </div>
        )}

        {/* ============================================================== */}
        {/* TAB 7: AI VEHICLE VERIFICATION & PORTAL SETTINGS               */}
        {/* ============================================================== */}
        {activeTab === "settings" && (
          <div className="max-w-2xl mx-auto space-y-5 animate-fade-in">
            <div className="bg-card border border-border rounded-3xl p-5 sm:p-7 shadow-card space-y-5">
              <div className="flex items-start justify-between gap-3 pb-4 border-b border-border">
                <div>
                  <h2 className="text-base sm:text-lg font-black text-foreground flex items-center gap-2">
                    <Sparkles className="w-5 h-5 text-primary" />
                    <span>NVIDIA Free AI API Settings</span>
                  </h2>
                  <p className="text-xs text-muted-foreground font-medium mt-0.5">
                    Configure your free NVIDIA NIM API key (from <span className="font-bold text-foreground">build.nvidia.com</span>) to automatically inspect driver vehicle photos, yellow plates, RC, Insurance & DL.
                  </p>
                </div>
                <span
                  className={`shrink-0 px-2.5 py-1 rounded-full text-[10px] font-black uppercase ${
                    aiSettings.hasNvidiaApiKey
                      ? "bg-green-500/15 text-green-700"
                      : "bg-amber-500/15 text-amber-700"
                  }`}
                >
                  {aiSettings.hasNvidiaApiKey ? "Connected ✅" : "Not Set"}
                </span>
              </div>

              <form onSubmit={handleSaveAiSettings} className="space-y-4">
                <div>
                  <div className="flex items-center justify-between mb-1">
                    <label className="text-xs font-black uppercase tracking-wider text-muted-foreground flex items-center gap-1.5">
                      <KeyRound className="w-3.5 h-3.5 text-primary" />
                      <span>NVIDIA NIM API Key</span>
                    </label>
                    {aiSettings.hasNvidiaApiKey && (
                      <span className="text-[11px] font-mono font-bold text-green-600">
                        Active: {aiSettings.nvidiaApiKeyMasked}
                      </span>
                    )}
                  </div>
                  <div className="relative">
                    <input
                      type={showApiKeyInput ? "text" : "password"}
                      placeholder={
                        aiSettings.hasNvidiaApiKey
                          ? "Enter a new nvapi-... key to replace existing key"
                          : "Paste your nvapi-... key from build.nvidia.com"
                      }
                      value={nvidiaApiKeyInput}
                      onChange={(e) => setNvidiaApiKeyInput(e.target.value)}
                      className="w-full pl-3.5 pr-10 py-2.5 bg-background border border-border rounded-xl text-xs sm:text-sm font-mono font-bold text-foreground focus:outline-none focus:ring-2 focus:ring-primary/40"
                    />
                    <button
                      type="button"
                      onClick={() => setShowApiKeyInput((v) => !v)}
                      className="absolute right-3 top-1/2 -translate-y-1/2 text-muted-foreground hover:text-foreground"
                      title={showApiKeyInput ? "Hide key" : "Show key"}
                    >
                      {showApiKeyInput ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                    </button>
                  </div>
                  <p className="text-[11px] text-muted-foreground mt-1">
                    Stored securely in PostgreSQL. Never exposed back in plaintext after saving.
                  </p>
                </div>

                <div>
                  <label className="block text-xs font-black uppercase tracking-wider text-muted-foreground mb-1">
                    NVIDIA Vision Model
                  </label>
                  <select
                    value={aiSettings.nvidiaVisionModel}
                    onChange={(e) => setAiSettings({ ...aiSettings, nvidiaVisionModel: e.target.value })}
                    className="w-full px-3 py-2.5 bg-background border border-border rounded-xl text-xs sm:text-sm font-bold text-foreground"
                  >
                    <option value="meta/llama-3.2-11b-vision-instruct">
                      meta/llama-3.2-11b-vision-instruct (Fast & Recommended)
                    </option>
                    <option value="meta/llama-3.2-90b-vision-instruct">
                      meta/llama-3.2-90b-vision-instruct (High Accuracy OCR)
                    </option>
                    <option value="nvidia/nemotron-3.5-super-vl-120b-a12b">
                      nvidia/nemotron-3.5-super-vl-120b-a12b (NVIDIA Nemotron VL)
                    </option>
                  </select>
                </div>

                <div className="pt-2 border-t border-border grid grid-cols-1 sm:grid-cols-2 gap-3">
                  <div>
                    <label className="block text-xs font-black uppercase tracking-wider text-muted-foreground mb-1">
                      Helpline Phone
                    </label>
                    <input
                      type="text"
                      value={aiSettings.contactPhone}
                      onChange={(e) => setAiSettings({ ...aiSettings, contactPhone: e.target.value })}
                      className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                    />
                  </div>
                  <div>
                    <label className="block text-xs font-black uppercase tracking-wider text-muted-foreground mb-1">
                      Dispatch WhatsApp
                    </label>
                    <input
                      type="text"
                      value={aiSettings.contactWhatsapp}
                      onChange={(e) => setAiSettings({ ...aiSettings, contactWhatsapp: e.target.value })}
                      className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                    />
                  </div>
                </div>

                <div className="pt-2 flex flex-col sm:flex-row gap-2">
                  {aiSettings.hasNvidiaApiKey && (
                    <button
                      type="button"
                      disabled={savingSettings}
                      onClick={handleClearNvidiaKey}
                      className="sm:w-1/3 py-2.5 rounded-xl border border-destructive text-destructive font-bold text-xs hover:bg-destructive/10 transition-colors"
                    >
                      Remove API Key
                    </button>
                  )}
                  <button
                    type="submit"
                    disabled={savingSettings}
                    className="flex-1 py-2.5 px-4 rounded-xl bg-primary hover:bg-primary/95 text-primary-foreground font-black text-xs flex items-center justify-center gap-2 shadow-md"
                  >
                    {savingSettings ? (
                      <RefreshCw className="w-4 h-4 animate-spin" />
                    ) : (
                      <Save className="w-4 h-4" />
                    )}
                    <span>Save AI & Portal Settings</span>
                  </button>
                </div>
              </form>
            </div>

            {/* Customer Password Reset & Account Lookup */}
            <div className="bg-card border border-border rounded-3xl p-5 sm:p-7 shadow-card space-y-4">
              <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2 pb-3 border-b border-border">
                <div>
                  <h2 className="text-base font-black text-foreground flex items-center gap-2">
                    <Users className="w-5 h-5 text-primary" />
                    <span>Customer Support & Password Reset</span>
                  </h2>
                  <p className="text-xs text-muted-foreground mt-0.5">
                    Customers contact +91 63740 70342 or +91 90252 32453 to request a password reset.
                  </p>
                </div>
                <button
                  type="button"
                  onClick={() => handleSearchCustomers(customerQuery)}
                  disabled={loadingCustomers}
                  className="px-3 py-1.5 rounded-xl bg-muted hover:bg-muted/80 text-xs font-black text-foreground"
                >
                  {loadingCustomers ? "Loading..." : "Load Customers"}
                </button>
              </div>
              <div className="flex gap-2">
                <input
                  type="text"
                  value={customerQuery}
                  onChange={(e) => setCustomerQuery(e.target.value)}
                  onKeyDown={(e) => e.key === "Enter" && handleSearchCustomers(customerQuery)}
                  placeholder="Search by customer name, mobile or email..."
                  className="flex-1 px-3 py-2 bg-background border border-border rounded-xl text-xs font-semibold"
                />
                <button
                  type="button"
                  onClick={() => handleSearchCustomers(customerQuery)}
                  className="px-4 py-2 rounded-xl bg-primary text-primary-foreground text-xs font-black"
                >
                  Search
                </button>
              </div>
              {Array.isArray(customerAccounts) && customerAccounts.length > 0 && (
                <div className="space-y-2 max-h-72 overflow-y-auto pr-1">
                  {customerAccounts.map((c) => (
                    <div
                      key={c.id}
                      className="flex items-center justify-between gap-3 p-3 rounded-xl bg-muted/40 border border-border text-xs"
                    >
                      <div className="min-w-0">
                        <p className="font-black text-foreground truncate">{c.name}</p>
                        <p className="text-muted-foreground truncate">
                          {c.phone} {c.email ? `• ${c.email}` : ""} • {c.totalBookings || 0} trips
                        </p>
                      </div>
                      <button
                        type="button"
                        onClick={() => handleResetCustomerPw(c)}
                        className="shrink-0 px-3 py-1.5 rounded-lg bg-amber-500/15 hover:bg-amber-500/25 text-amber-700 font-black text-[11px]"
                      >
                        Reset Password
                      </button>
                    </div>
                  ))}
                </div>
              )}
            </div>

            {/* Admin Activity Audit Log */}
            <div className="bg-card border border-border rounded-3xl p-5 sm:p-7 shadow-card space-y-4">
              <div className="flex items-center justify-between gap-3 pb-3 border-b border-border">
                <div>
                  <h2 className="text-base sm:text-lg font-black text-foreground flex items-center gap-2">
                    <ShieldCheck className="w-5 h-5 text-primary" />
                    <span>Admin Activity Audit Log</span>
                  </h2>
                  <p className="text-xs text-muted-foreground font-medium mt-0.5">
                    Tracks KYC inspections, driver edits, pricing updates, and superuser booking corrections.
                  </p>
                </div>
                <button
                  type="button"
                  onClick={loadActivityLogs}
                  className="px-3 py-1.5 rounded-xl border border-border text-xs font-bold hover:bg-muted"
                >
                  {loadingActivityLogs ? "Loading..." : "Refresh"}
                </button>
              </div>
              {!Array.isArray(activityLogs) || activityLogs.length === 0 ? (
                <p className="text-xs text-muted-foreground font-semibold">No recent admin audit events recorded yet.</p>
              ) : (
                <div className="space-y-2 max-h-72 overflow-y-auto pr-1">
                  {activityLogs.map((log) => (
                    <div key={log.id} className="p-3 rounded-xl bg-muted/40 border border-border text-xs space-y-0.5">
                      <div className="flex items-center justify-between gap-2">
                        <span className="font-black text-foreground">{log.action}</span>
                        <span className="text-[10px] font-semibold text-muted-foreground">
                          {log.createdAt ? new Date(log.createdAt).toLocaleString("en-IN") : ""}
                        </span>
                      </div>
                      <p className="text-[11px] font-semibold text-primary">
                        {log.actor || "Admin"} {log.targetType ? `• ${log.targetType} #${log.targetId}` : ""}
                      </p>
                      {log.details && <p className="text-[11px] text-muted-foreground">{log.details}</p>}
                    </div>
                  ))}
                </div>
              )}
            </div>
          </div>
        )}
      </main>

      {/* ============================================================== */}
      {/* MODAL 1: DISPATCH VOUCHER / DRIVER ASSIGNMENT MODAL            */}
      {/* ============================================================== */}
      {editingBooking && (() => {
        const isClosedBooking =
          editingBooking.initialStatus === "completed" ||
          editingBooking.initialStatus === "cancelled";
        return (
        <div className="fixed inset-0 z-50 bg-black/60 backdrop-blur-sm flex items-center justify-center p-2.5 sm:p-4 overflow-y-auto">
          <div className="bg-card border border-border rounded-2xl sm:rounded-3xl p-4 sm:p-6 max-w-lg w-full shadow-2xl animate-fade-in my-auto max-h-[92vh] flex flex-col">
            <div className="flex items-center justify-between pb-3 border-b border-border mb-3.5 shrink-0">
              <div>
                <h3 className="text-base sm:text-lg font-black text-foreground flex items-center gap-2">
                  <span>
                    {isClosedBooking
                      ? `Trip Summary (Read-Only): ${editingBooking.bookingId}`
                      : `Dispatch Voucher: ${editingBooking.bookingId}`}
                  </span>
                </h3>
                <p className="text-xs text-muted-foreground">
                  Customer: <strong className="text-foreground">{editingBooking.customerName}</strong> ({editingBooking.customerPhone})
                </p>
              </div>
              <button
                type="button"
                onClick={() => setEditingBooking(null)}
                className="p-1.5 text-muted-foreground hover:text-foreground rounded-lg hover:bg-muted"
                aria-label="Close"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            {isClosedBooking && (
              <div className="mb-3 px-3 py-2.5 rounded-xl bg-muted border border-border text-xs space-y-2">
                <div className="flex items-center justify-between gap-2">
                  <span className="font-bold text-muted-foreground">
                    This trip is {editingBooking.initialStatus} and locked (read-only).
                  </span>
                  {currentUser?.isSuperuser !== false && (
                    <button
                      type="button"
                      onClick={() => setCorrectionMode((v) => !v)}
                      className="shrink-0 px-2.5 py-1 rounded-lg bg-amber-500/15 hover:bg-amber-500/25 text-amber-800 font-black text-[11px]"
                    >
                      {correctionMode ? "Cancel Correction" : "Superuser Correction"}
                    </button>
                  )}
                </div>
                {correctionMode && (
                  <input
                    type="text"
                    placeholder="Mandatory correction reason (recorded in audit log)..."
                    value={correctionReason}
                    onChange={(e) => setCorrectionReason(e.target.value)}
                    className="w-full px-3 py-2 bg-background border border-amber-500/40 rounded-lg text-xs font-bold"
                  />
                )}
              </div>
            )}

            <form onSubmit={(e) => !isClosedBooking && handleSaveBookingModal(e, false, false)} className="overflow-y-auto pr-1 space-y-3.5 flex-1">
              <fieldset disabled={isClosedBooking && !correctionMode} className="space-y-3.5 border-0 p-0 m-0">
              <div>
                <label className="block text-xs font-black uppercase tracking-wider text-muted-foreground mb-1">
                  Trip Status
                </label>
                <select
                  value={editingBooking.status}
                  onChange={(e) => setEditingBooking({ ...editingBooking, status: e.target.value })}
                  className="w-full px-3 py-2 bg-background border border-border rounded-xl text-sm font-bold focus:outline-none focus:ring-2 focus:ring-primary"
                >
                  <option value="pending">Pending Confirmation</option>
                  <option value="quotation_sent">Quotation Sent</option>
                  <option value="confirmed">Confirmed</option>
                  <option value="driver_assigned">Driver Assigned</option>
                  <option value="in_progress">Trip In Progress</option>
                  <option value="completed">Trip Completed</option>
                  <option value="cancelled">Cancelled</option>
                </select>
              </div>

              {editingBooking.status === "cancelled" && (
                <div className="bg-destructive/10 p-3 rounded-xl border border-destructive/20 animate-fade-in">
                  <label className="block text-xs font-black uppercase tracking-wider text-destructive mb-1">
                    Cancellation Reason *
                  </label>
                  <input
                    type="text"
                    placeholder="E.g. Customer cancelled journey, found alternative cab, postponed..."
                    value={editingBooking.cancellationReason || ""}
                    onChange={(e) => setEditingBooking({ ...editingBooking, cancellationReason: e.target.value })}
                    className="w-full px-3 py-2 bg-background border border-destructive/40 rounded-xl text-xs font-bold text-foreground focus:outline-none focus:ring-1 focus:ring-destructive"
                  />
                </div>
              )}

              {/* Quick Select from Registered Drivers */}
              {drivers.length > 0 && (
                <div>
                  <label className="block text-xs font-black uppercase tracking-wider text-muted-foreground mb-1">
                    Quick Assign Registered Driver
                  </label>
                  <select
                    onChange={(e) => handleSelectDriverForBooking(e.target.value)}
                    className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-bold text-foreground focus:outline-none"
                    defaultValue=""
                  >
                    <option value="" disabled>-- Select a registered driver --</option>
                    {drivers.map((drv) => (
                      <option key={drv.id} value={drv.id}>
                        {drv.name} ({drv.phone}) - {drv.status === "active" ? "🟢 Available" : "🔵 " + drv.status}
                      </option>
                    ))}
                  </select>
                </div>
              )}

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5 sm:gap-3">
                <div>
                  <label className="block text-xs font-black uppercase tracking-wider text-muted-foreground mb-1">
                    Driver Name
                  </label>
                  <input
                    type="text"
                    placeholder="E.g. Murugan"
                    value={editingBooking.driverName || ""}
                    onChange={(e) => handleDriverFieldChange("driverName", e.target.value)}
                    className="w-full px-3 py-2 bg-background border border-border rounded-xl text-sm font-bold"
                  />
                </div>

                <div>
                  <label className="block text-xs font-black uppercase tracking-wider text-muted-foreground mb-1">
                    Driver Phone
                  </label>
                  <input
                    type="text"
                    placeholder="+91 98765 43210"
                    value={editingBooking.driverPhone || ""}
                    onChange={(e) => handleDriverFieldChange("driverPhone", e.target.value)}
                    className="w-full px-3 py-2 bg-background border border-border rounded-xl text-sm font-bold"
                  />
                </div>
              </div>

              <div>
                <label className="block text-xs font-black uppercase tracking-wider text-muted-foreground mb-1">
                  Vehicle Registration Number
                </label>
                <input
                  type="text"
                  placeholder="PY-01-AB-1234"
                  value={editingBooking.vehicleNumber || ""}
                  onChange={(e) => handleDriverFieldChange("vehicleNumber", e.target.value.toUpperCase())}
                  className="w-full px-3 py-2 bg-background border border-border rounded-xl text-sm font-bold uppercase"
                />
              </div>

              {/* Itemized Billing: Start (Base + Allowance) & Close (Toll + Other) */}
              <div className="p-3 bg-muted/40 rounded-2xl border border-border space-y-2.5">
                <span className="block text-[10px] font-black uppercase tracking-wider text-primary">
                  Trip Billing & Closing Settlement
                </span>

                <div className="grid grid-cols-2 gap-2.5">
                  <div>
                    <label className="block text-[10px] font-black uppercase text-muted-foreground mb-1">
                      Base Fare (₹)
                    </label>
                    <input
                      type="number"
                      min="0"
                      value={roundVal(editingBooking.baseFare)}
                      onChange={(e) => handleBillingComponentChange("baseFare", e.target.value)}
                      className="w-full px-2.5 py-2 bg-background border border-border rounded-xl text-sm font-bold"
                    />
                  </div>
                  <div>
                    <label className="block text-[10px] font-black uppercase text-muted-foreground mb-1">
                      Driver Allowance (₹)
                    </label>
                    <input
                      type="number"
                      min="0"
                      value={roundVal(editingBooking.driverAllowance)}
                      onChange={(e) => handleBillingComponentChange("driverAllowance", e.target.value)}
                      className="w-full px-2.5 py-2 bg-background border border-border rounded-xl text-sm font-bold"
                    />
                  </div>
                  <div>
                    <label className="block text-[10px] font-black uppercase text-muted-foreground mb-1">
                      Toll Charges (₹)
                    </label>
                    <input
                      type="number"
                      min="0"
                      value={roundVal(editingBooking.tollCharges)}
                      onChange={(e) => handleBillingComponentChange("tollCharges", e.target.value)}
                      className="w-full px-2.5 py-2 bg-background border border-border rounded-xl text-sm font-bold"
                    />
                  </div>
                  <div>
                    <label className="block text-[10px] font-black uppercase text-muted-foreground mb-1">
                      Other Charges (₹)
                    </label>
                    <input
                      type="number"
                      min="0"
                      value={roundVal(editingBooking.otherCharges)}
                      onChange={(e) => handleBillingComponentChange("otherCharges", e.target.value)}
                      className="w-full px-2.5 py-2 bg-background border border-border rounded-xl text-sm font-bold"
                    />
                  </div>
                </div>

                <div>
                  <label className="block text-[10px] font-black uppercase text-muted-foreground mb-1">
                    Other Charges Note (Parking / Permit / Wait)
                  </label>
                  <input
                    type="text"
                    placeholder="E.g. Parking, State permit, Hill charge..."
                    value={editingBooking.otherChargesNote || ""}
                    onChange={(e) => handleBillingComponentChange("otherChargesNote", e.target.value)}
                    className="w-full px-2.5 py-1.5 bg-background border border-border rounded-xl text-xs font-semibold"
                  />
                </div>

                <div className="grid grid-cols-3 gap-2 sm:gap-2.5 pt-1 border-t border-border/60">
                  <div>
                    <label className="block text-[11px] font-black uppercase tracking-wider text-muted-foreground mb-1">
                      Total Fare (₹)
                    </label>
                    <input
                      type="number"
                      readOnly
                      value={roundVal(editingBooking.actualFare)}
                      className="w-full px-2.5 sm:px-3 py-2 bg-muted border border-border rounded-xl text-sm font-black text-primary"
                    />
                  </div>

                  <div>
                    <label className="block text-[11px] font-black uppercase tracking-wider text-muted-foreground mb-1">
                      Advance (₹)
                    </label>
                    <input
                      type="number"
                      min="0"
                      value={roundVal(editingBooking.advancePaid)}
                      onChange={(e) => handleBillingComponentChange("advancePaid", e.target.value)}
                      className="w-full px-2.5 sm:px-3 py-2 bg-background border border-border rounded-xl text-sm font-bold"
                    />
                  </div>

                  <div>
                    <label className="block text-[11px] font-black uppercase tracking-wider text-muted-foreground mb-1">
                      Balance (₹)
                    </label>
                    <input
                      type="number"
                      value={roundVal(editingBooking.balanceAmount)}
                      onChange={(e) => {
                        const bal = roundVal(e.target.value);
                        setEditingBooking({
                          ...editingBooking,
                          balanceAmount: bal,
                        });
                      }}
                      className="w-full px-2.5 sm:px-3 py-2 bg-background border border-border rounded-xl text-sm font-bold"
                    />
                  </div>
                </div>
              </div>

              <div>
                <label className="block text-xs font-black uppercase tracking-wider text-muted-foreground mb-1">
                  Admin Internal Notes
                </label>
                <textarea
                  rows={2}
                  placeholder="Customer requested child seat, pickup from hotel lobby..."
                  value={editingBooking.adminNotes || ""}
                  onChange={(e) => setEditingBooking({ ...editingBooking, adminNotes: e.target.value })}
                  className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-medium resize-none"
                />
              </div>

              {/* Booking Audit Timeline & History */}
              {editingBooking.statusHistory && editingBooking.statusHistory.length > 0 && (
                <div className="bg-muted/40 p-3 rounded-2xl border border-border">
                  <details className="text-xs">
                    <summary className="font-bold text-muted-foreground cursor-pointer hover:text-foreground flex items-center justify-between">
                      <span>📜 Booking Timeline & History ({editingBooking.statusHistory.length})</span>
                      <span className="text-[10px] text-primary">View Log</span>
                    </summary>
                    <div className="mt-2.5 space-y-2 pl-2 border-l-2 border-primary/40">
                      {editingBooking.statusHistory.map((h, i) => (
                        <div key={i} className="text-[11px]">
                          <p className="font-bold text-foreground">
                            {h.from ? `${h.from.toUpperCase()} ➔ ${h.to.toUpperCase()}` : (h.status || "Update").toUpperCase()}
                          </p>
                          <p className="text-muted-foreground">{h.note}</p>
                          <p className="text-[10px] text-muted-foreground/70">
                            {new Date(h.timestamp).toLocaleString("en-IN")}
                          </p>
                        </div>
                      ))}
                    </div>
                  </details>
                </div>
              )}

              {/* Instant WhatsApp Dispatch Panel */}
              <div className="bg-muted/50 p-3 sm:p-3.5 rounded-2xl border border-border space-y-2">
                <div className="flex items-center justify-between">
                  <div className="flex items-center gap-1.5 text-xs font-black uppercase text-foreground">
                    <MessageCircle className="w-4 h-4 text-green-600" />
                    <span>WhatsApp Dispatch Desk</span>
                  </div>
                  <span className="text-[10px] text-muted-foreground font-semibold">
                    Direct WhatsApp
                  </span>
                </div>

                <div className="p-2.5 bg-background rounded-xl border border-border text-xs space-y-1">
                  <div className="flex items-center justify-between">
                    <span className="text-muted-foreground">Assigned Driver:</span>
                    <span className={editingBooking.driverPhone ? "font-bold text-foreground" : "text-amber-500 font-semibold italic"}>
                      {editingBooking.driverName ? `${editingBooking.driverName} (${editingBooking.driverPhone})` : (editingBooking.driverPhone || "Not assigned")}
                    </span>
                  </div>
                  <div className="flex items-center justify-between">
                    <span className="text-muted-foreground">Route:</span>
                    <span className="font-bold text-foreground truncate max-w-[200px]">
                      {editingBooking.pickup} ➔ {editingBooking.drop}
                    </span>
                  </div>
                  <div className="flex items-center justify-between">
                    <span className="text-muted-foreground">Fare & Collection:</span>
                    <span className="font-black text-primary">
                      Total {formatInr(editingBooking.actualFare)} | Collect {formatInr(editingBooking.balanceAmount)}
                    </span>
                  </div>
                </div>

                <div className="grid grid-cols-1 sm:grid-cols-2 gap-2">
                  <button
                    type="button"
                    onClick={() => handleSendDriverWhatsApp(editingBooking)}
                    disabled={!editingBooking.driverPhone}
                    className="py-2.5 px-3 rounded-xl bg-blue-600 hover:bg-blue-700 disabled:opacity-40 disabled:cursor-not-allowed text-white font-bold text-xs flex items-center justify-center gap-1.5 shadow-sm transition-all min-h-[42px]"
                  >
                    <Car className="w-4 h-4 shrink-0" />
                    <span>Send Duty to Driver</span>
                  </button>

                  <button
                    type="button"
                    onClick={() => handleSendCustomerWhatsApp(editingBooking)}
                    className="py-2.5 px-3 rounded-xl bg-green-600 hover:bg-green-700 text-white font-bold text-xs flex items-center justify-center gap-1.5 shadow-sm transition-all min-h-[42px]"
                  >
                    <MessageCircle className="w-4 h-4 shrink-0" />
                    <span>Send Voucher to Customer</span>
                  </button>
                </div>

                {!editingBooking.driverPhone && (
                  <p className="text-[11px] text-amber-600 dark:text-amber-400 font-semibold">
                    💡 Enter driver mobile above to send trip duty slip directly to driver WhatsApp.
                  </p>
                )}
              </div>

              </fieldset>
              {/* Action Buttons */}
              <div className="pt-2 border-t border-border flex flex-col sm:flex-row gap-2 shrink-0">
                <button
                  type="button"
                  onClick={() => {
                    setCorrectionMode(false);
                    setCorrectionReason("");
                    setEditingBooking(null);
                  }}
                  className={
                    isClosedBooking && !correctionMode
                      ? "w-full py-2.5 rounded-xl bg-primary text-primary-foreground font-black text-xs min-h-[42px]"
                      : "order-3 sm:order-1 sm:w-1/4 py-2.5 rounded-xl border border-border text-foreground font-bold text-xs hover:bg-muted min-h-[42px]"
                  }
                >
                  {isClosedBooking ? "Close" : "Cancel"}
                </button>
                {isClosedBooking && correctionMode && (
                  <button
                    type="button"
                    disabled={savingCorrection}
                    onClick={handleSaveBookingCorrection}
                    className="order-1 sm:order-2 flex-1 py-2.5 rounded-xl bg-amber-600 hover:bg-amber-700 text-white font-black text-xs flex items-center justify-center gap-1.5 shadow-sm min-h-[42px]"
                  >
                    <span>{savingCorrection ? "Logging Correction..." : "Save Audited Correction"}</span>
                  </button>
                )}
                {!isClosedBooking && (
                  <>
                    <button
                      type="button"
                      disabled={savingBooking}
                      onClick={(e) => handleSaveBookingModal(e, false, false)}
                      className="order-2 sm:order-2 sm:w-3/8 py-2.5 rounded-xl border border-border bg-card hover:bg-muted text-foreground font-black text-xs flex items-center justify-center gap-1.5 shadow-sm min-h-[42px]"
                    >
                      {savingBooking ? (
                        <RefreshCw className="w-4 h-4 animate-spin" />
                      ) : (
                        <Save className="w-4 h-4" />
                      )}
                      <span>Save Changes</span>
                    </button>
                    <button
                      type="button"
                      disabled={savingBooking || !editingBooking.driverPhone}
                      onClick={(e) => handleSaveBookingModal(e, false, true)}
                      className="order-1 sm:order-3 sm:flex-1 py-2.5 rounded-xl bg-green-600 hover:bg-green-700 disabled:opacity-40 disabled:cursor-not-allowed text-white font-black text-xs flex items-center justify-center gap-1.5 shadow-md min-h-[42px]"
                      title="Save dispatch updates and send duty details to driver via WhatsApp"
                    >
                      <MessageCircle className="w-4 h-4 shrink-0" />
                      <span>Save & WhatsApp Driver</span>
                    </button>
                  </>
                )}
              </div>
            </form>
          </div>
        </div>
        );
      })()}

      {/* ============================================================== */}
      {/* MODAL 2: REGISTER / EDIT DRIVER & PASSWORD CRUD MODAL          */}
      {/* ============================================================== */}
      {driverModalOpen && (
        <div className="fixed inset-0 z-50 bg-black/60 backdrop-blur-sm flex items-center justify-center p-3 sm:p-4">
          <div className="bg-card border border-border rounded-3xl p-5 sm:p-7 max-w-lg w-full shadow-2xl animate-fade-in max-h-[88vh] overflow-y-auto">
            <div className="flex items-center justify-between pb-3.5 border-b border-border mb-4">
              <h3 className="text-base sm:text-lg font-black text-foreground flex items-center gap-2">
                <UserCheck className="w-5 h-5 text-primary" />
                <span>{editingDriver ? "Edit Driver & Reset Password" : "Register New Driver"}</span>
              </h3>
              <button
                onClick={() => {
                  setDriverModalOpen(false);
                  setEditingDriver(null);
                }}
                className="p-1.5 text-muted-foreground hover:text-foreground rounded-lg"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <form onSubmit={handleCreateOrUpdateDriver} className="space-y-3.5">
              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                <div>
                  <label className="block text-xs font-bold uppercase text-muted-foreground mb-1">
                    Driver Full Name *
                  </label>
                  <input
                    type="text"
                    required
                    placeholder="E.g. Murugan K"
                    value={newDriver.name}
                    onChange={(e) => setNewDriver({ ...newDriver, name: e.target.value })}
                    className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                  />
                </div>
                <div>
                  <label className="block text-xs font-bold uppercase text-muted-foreground mb-1">
                    Mobile Number *
                  </label>
                  <input
                    type="text"
                    required
                    placeholder="9840123456"
                    value={newDriver.phone}
                    onChange={(e) => setNewDriver({ ...newDriver, phone: e.target.value })}
                    className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                  />
                </div>
              </div>

              {/* Admin Password & PIN Management Box */}
              <div className="bg-muted/50 border border-border rounded-2xl p-3 space-y-2.5">
                <div className="flex items-center gap-1.5 text-[11px] font-black uppercase text-primary">
                  <KeyRound className="w-3.5 h-3.5" />
                  <span>{editingDriver ? "Change Driver Portal / App Password" : "Set Driver Login Password"}</span>
                </div>
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                  <div>
                    <label className="block text-[10px] font-bold uppercase text-muted-foreground mb-1">
                      {editingDriver ? "New Password (Optional)" : "Login Password (min 6 chars)"}
                    </label>
                    <div className="relative">
                      <input
                        type={showDriverPassword ? "text" : "password"}
                        placeholder={editingDriver ? "Leave blank to keep existing" : "Min 6 characters"}
                        value={newDriver.newPassword}
                        onChange={(e) => setNewDriver({ ...newDriver, newPassword: e.target.value })}
                        className="w-full pl-3 pr-9 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                      />
                      <button
                        type="button"
                        onClick={() => setShowDriverPassword((v) => !v)}
                        className="absolute right-2.5 top-1/2 -translate-y-1/2 text-muted-foreground"
                      >
                        {showDriverPassword ? <EyeOff className="w-3.5 h-3.5" /> : <Eye className="w-3.5 h-3.5" />}
                      </button>
                    </div>
                  </div>
                  <div>
                    <label className="block text-[10px] font-bold uppercase text-muted-foreground mb-1">
                      Security PIN (4-Digit Optional)
                    </label>
                    <input
                      type="text"
                      maxLength={6}
                      placeholder={editingDriver ? "Leave blank to keep" : "E.g. 4321"}
                      value={newDriver.recoveryPin}
                      onChange={(e) => setNewDriver({ ...newDriver, recoveryPin: e.target.value })}
                      className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                    />
                  </div>
                </div>
              </div>

              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label className="block text-xs font-bold uppercase text-muted-foreground mb-1">
                    Driving License No
                  </label>
                  <input
                    type="text"
                    placeholder="PY-01-20180005678"
                    value={newDriver.licenseNumber}
                    onChange={(e) => setNewDriver({ ...newDriver, licenseNumber: e.target.value.toUpperCase() })}
                    className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-bold uppercase"
                  />
                </div>
                <div>
                  <label className="block text-xs font-bold uppercase text-muted-foreground mb-1">
                    City
                  </label>
                  <input
                    type="text"
                    placeholder="Pondicherry"
                    value={newDriver.city}
                    onChange={(e) => setNewDriver({ ...newDriver, city: e.target.value })}
                    className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                  />
                </div>
              </div>

              <div className="grid grid-cols-3 gap-2.5">
                <div>
                  <label className="block text-[11px] font-bold uppercase text-muted-foreground mb-1">
                    Category
                  </label>
                  <select
                    value={newDriver.vehicleCategory}
                    onChange={(e) => setNewDriver({ ...newDriver, vehicleCategory: e.target.value })}
                    className="w-full px-2.5 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                  >
                    <option value="sedan">Sedan</option>
                    <option value="muv">MUV</option>
                    <option value="innova">Innova</option>
                    <option value="crysta">Crysta</option>
                  </select>
                </div>
                <div>
                  <label className="block text-[11px] font-bold uppercase text-muted-foreground mb-1">
                    Vehicle Model
                  </label>
                  <input
                    type="text"
                    placeholder="Maruti Dzire"
                    value={newDriver.vehicleModel}
                    onChange={(e) => setNewDriver({ ...newDriver, vehicleModel: e.target.value })}
                    className="w-full px-2.5 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                  />
                </div>
                <div>
                  <label className="block text-[11px] font-bold uppercase text-muted-foreground mb-1">
                    Vehicle Reg No
                  </label>
                  <input
                    type="text"
                    placeholder="PY-01-CB-4521"
                    value={newDriver.vehicleNumber}
                    onChange={(e) => setNewDriver({ ...newDriver, vehicleNumber: e.target.value.toUpperCase() })}
                    className="w-full px-2.5 py-2 bg-background border border-border rounded-xl text-xs font-bold uppercase"
                  />
                </div>
              </div>

              <div className="grid grid-cols-2 gap-3 items-center">
                <div>
                  <label className="block text-xs font-bold uppercase text-muted-foreground mb-1">
                    Account Status
                  </label>
                  <select
                    value={newDriver.status}
                    onChange={(e) => setNewDriver({ ...newDriver, status: e.target.value })}
                    className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                  >
                    <option value="active">Active & Ready</option>
                    <option value="on_duty">On Duty</option>
                    <option value="pending">Pending Approval</option>
                    <option value="suspended">Suspended</option>
                    <option value="rejected">Rejected</option>
                  </select>
                </div>
                <label className="flex items-center gap-2 text-xs font-bold text-foreground pt-4 cursor-pointer">
                  <input
                    type="checkbox"
                    checked={Boolean(newDriver.documentsApproved)}
                    onChange={(e) => setNewDriver({ ...newDriver, documentsApproved: e.target.checked })}
                    className="rounded"
                  />
                  <span>Documents Approved</span>
                </label>
              </div>

              <div className="pt-2 flex gap-3">
                <button
                  type="button"
                  onClick={() => {
                    setDriverModalOpen(false);
                    setEditingDriver(null);
                  }}
                  className="w-1/3 py-2.5 rounded-xl border border-border text-foreground font-bold text-xs"
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  disabled={savingDriver}
                  className="w-2/3 py-2.5 rounded-xl bg-primary text-primary-foreground font-black text-xs shadow-md"
                >
                  {savingDriver
                    ? "Saving..."
                    : editingDriver
                    ? "Save Driver Changes"
                    : "Register Driver"}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* ============================================================== */}
      {/* MODAL 3: ADD / EDIT VEHICLE MODAL                              */}
      {/* ============================================================== */}
      {vehicleModalOpen && (
        <div className="fixed inset-0 z-50 bg-black/60 backdrop-blur-sm flex items-center justify-center p-3 sm:p-4">
          <div className="bg-card border border-border rounded-3xl p-5 sm:p-7 max-w-md w-full shadow-2xl animate-fade-in max-h-[88vh] overflow-y-auto">
            <div className="flex items-center justify-between pb-3.5 border-b border-border mb-4">
              <h3 className="text-base sm:text-lg font-black text-foreground flex items-center gap-2">
                <Car className="w-5 h-5 text-primary" />
                <span>{editingVehicle ? "Edit Vehicle & Compliance Dates" : "Add Vehicle to Fleet"}</span>
              </h3>
              <button
                onClick={() => {
                  setVehicleModalOpen(false);
                  setEditingVehicle(null);
                }}
                className="p-1.5 text-muted-foreground hover:text-foreground rounded-lg"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <form onSubmit={handleCreateOrUpdateVehicle} className="space-y-3.5">
              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label className="block text-xs font-bold uppercase text-muted-foreground mb-1">
                    Vehicle Category *
                  </label>
                  <select
                    value={newVehicle.category}
                    onChange={(e) => setNewVehicle({ ...newVehicle, category: e.target.value })}
                    className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                  >
                    <option value="sedan">Sedan (Dzire / Etios)</option>
                    <option value="muv">MUV / SUV (Ertiga)</option>
                    <option value="innova">Innova 6+1</option>
                    <option value="crysta">Innova Crysta Luxury</option>
                  </select>
                </div>
                <div>
                  <label className="block text-xs font-bold uppercase text-muted-foreground mb-1">
                    Assigned Driver
                  </label>
                  <select
                    value={newVehicle.assignedDriverId || ""}
                    onChange={(e) => setNewVehicle({ ...newVehicle, assignedDriverId: e.target.value })}
                    className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                  >
                    <option value="">Unassigned</option>
                    {drivers.map((d) => (
                      <option key={d.id} value={d.id}>{d.name}</option>
                    ))}
                  </select>
                </div>
              </div>

              <div>
                <label className="block text-xs font-bold uppercase text-muted-foreground mb-1">
                  Model & Variant *
                </label>
                <input
                  type="text"
                  required
                  placeholder="E.g. Toyota Innova Crysta 2.4 ZX"
                  value={newVehicle.modelName}
                  onChange={(e) => setNewVehicle({ ...newVehicle, modelName: e.target.value })}
                  className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                />
              </div>

              <div>
                <label className="block text-xs font-bold uppercase text-muted-foreground mb-1">
                  Registration Number *
                </label>
                <input
                  type="text"
                  required
                  placeholder="PY-01-EF-8902"
                  value={newVehicle.registrationNumber}
                  onChange={(e) => setNewVehicle({ ...newVehicle, registrationNumber: e.target.value.toUpperCase() })}
                  className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-bold uppercase"
                />
              </div>

              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label className="block text-[11px] font-bold uppercase text-muted-foreground mb-1">
                    Insurance Expiry
                  </label>
                  <input
                    type="date"
                    value={newVehicle.insuranceExpiry}
                    onChange={(e) => setNewVehicle({ ...newVehicle, insuranceExpiry: e.target.value })}
                    className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                  />
                </div>
                <div>
                  <label className="block text-[11px] font-bold uppercase text-muted-foreground mb-1">
                    Fitness Expiry (FC)
                  </label>
                  <input
                    type="date"
                    value={newVehicle.fitnessExpiry}
                    onChange={(e) => setNewVehicle({ ...newVehicle, fitnessExpiry: e.target.value })}
                    className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                  />
                </div>
                <div>
                  <label className="block text-[11px] font-bold uppercase text-muted-foreground mb-1">
                    RC Expiry
                  </label>
                  <input
                    type="date"
                    value={newVehicle.rcExpiry}
                    onChange={(e) => setNewVehicle({ ...newVehicle, rcExpiry: e.target.value })}
                    className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                  />
                </div>
                <div>
                  <label className="block text-[11px] font-bold uppercase text-muted-foreground mb-1">
                    State Permit Expiry
                  </label>
                  <input
                    type="date"
                    value={newVehicle.permitExpiry}
                    onChange={(e) => setNewVehicle({ ...newVehicle, permitExpiry: e.target.value })}
                    className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                  />
                </div>
                <div className="col-span-2">
                  <label className="block text-[11px] font-bold uppercase text-muted-foreground mb-1">
                    PUC (Pollution) Expiry
                  </label>
                  <input
                    type="date"
                    value={newVehicle.pucExpiry}
                    onChange={(e) => setNewVehicle({ ...newVehicle, pucExpiry: e.target.value })}
                    className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-bold"
                  />
                </div>
              </div>

              <div className="pt-2 flex gap-3">
                <button
                  type="button"
                  onClick={() => {
                    setVehicleModalOpen(false);
                    setEditingVehicle(null);
                  }}
                  className="w-1/3 py-2.5 rounded-xl border border-border text-foreground font-bold text-xs"
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  disabled={savingVehicle}
                  className="w-2/3 py-2.5 rounded-xl bg-primary text-primary-foreground font-black text-xs shadow-md"
                >
                  {savingVehicle ? "Saving..." : editingVehicle ? "Save Vehicle Docs" : "Add to Fleet"}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* ============================================================== */}
      {/* MODAL 4: DRIVER KYC & DOCUMENT REVIEW MODAL                     */}
      {/* ============================================================== */}
      {reviewingDriver && (
        <div className="fixed inset-0 z-50 bg-black/60 backdrop-blur-sm flex items-center justify-center p-2.5 sm:p-4">
          <div className="bg-card border border-border rounded-3xl p-4 sm:p-7 max-w-2xl w-full shadow-2xl animate-fade-in max-h-[90vh] overflow-y-auto space-y-4">
            <div className="flex items-center justify-between pb-3.5 border-b border-border">
              <div>
                <h3 className="text-base sm:text-lg font-black text-foreground">
                  Driver Document Review: {reviewingDriver.name}
                </h3>
                <p className="text-xs text-muted-foreground font-semibold">
                  Mobile: {reviewingDriver.phone} • Status: {reviewingDriver.status}
                </p>
              </div>
              <button
                onClick={() => setReviewingDriver(null)}
                className="p-1.5 text-muted-foreground hover:text-foreground rounded-lg"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            {/* Document Details Grid */}
            <div className="bg-muted/50 p-4 rounded-2xl border border-border space-y-2 text-xs">
              <div className="flex justify-between">
                <span className="text-muted-foreground font-semibold">Driving Licence (DL):</span>
                <span className="font-bold text-foreground font-mono">{reviewingDriver.licenseNumber || "Not submitted"}</span>
              </div>
              <div className="flex justify-between">
                <span className="text-muted-foreground font-semibold">Licence Expiry:</span>
                <span className="font-bold text-foreground">{reviewingDriver.licenseExpiry || "Not specified"}</span>
              </div>
              <div className="flex justify-between">
                <span className="text-muted-foreground font-semibold">Aadhaar / ID Card:</span>
                <span className="font-bold text-foreground font-mono">{reviewingDriver.aadhaarNumber || "Submitted"}</span>
              </div>
              <div className="flex justify-between">
                <span className="text-muted-foreground font-semibold">Address / City:</span>
                <span className="font-bold text-foreground">{reviewingDriver.address || "Pondicherry"}, {reviewingDriver.city || "Pondicherry"}</span>
              </div>
              <div className="flex justify-between">
                <span className="text-muted-foreground font-semibold">Vehicle Category & Model:</span>
                <span className="font-bold uppercase text-foreground">{reviewingDriver.vehicleCategory || "Sedan"} • {reviewingDriver.vehicleModel || "Registered Cab"}</span>
              </div>
              <div className="flex justify-between">
                <span className="text-muted-foreground font-semibold">Vehicle Number Plate:</span>
                <span className="font-black uppercase text-primary tracking-wider">{reviewingDriver.vehicleNumber || "PY-01"}</span>
              </div>
              <div className="flex justify-between">
                <span className="text-muted-foreground font-semibold">RC Book Number:</span>
                <span className="font-bold text-foreground uppercase">{reviewingDriver.rcNumber || "Verified"}</span>
              </div>
              <div className="flex justify-between">
                <span className="text-muted-foreground font-semibold">Insurance Expiry:</span>
                <span className="font-bold text-foreground">{reviewingDriver.insuranceExpiry || "Valid"}</span>
              </div>
              <div className="flex justify-between">
                <span className="text-muted-foreground font-semibold">Fitness Certificate Expiry:</span>
                <span className="font-bold text-foreground">{reviewingDriver.fitnessExpiry || "Valid"}</span>
              </div>
            </div>

            {/* Uploaded Vehicle Photos & KYC Files (Optimized Base64) */}
            <div className="space-y-2">
              <div className="flex items-center justify-between">
                <span className="text-xs font-black uppercase text-muted-foreground flex items-center gap-1.5">
                  <Camera className="w-3.5 h-3.5 text-primary" />
                  <span>Uploaded Vehicle Photos & KYC Docs</span>
                </span>
              </div>
              {loadingKycDocs ? (
                <div className="p-4 rounded-xl bg-muted/50 text-xs font-semibold text-muted-foreground text-center">
                  Decrypting KYC documents securely...
                </div>
              ) : reviewingDriver.kycFiles && Object.values(reviewingDriver.kycFiles).some(Boolean) ? (
                <div className="grid grid-cols-2 sm:grid-cols-3 gap-2.5">
                  {[
                    { key: "vehicleFrontPhoto", label: "Front + Plate" },
                    { key: "vehicleInteriorPhoto", label: "Interior / Cabin" },
                    { key: "rcDocument", label: "RC Book" },
                    { key: "insuranceDocument", label: "Insurance" },
                    { key: "licenseDocument", label: "Driving Licence" },
                  ]
                    .filter((item) => Boolean(reviewingDriver.kycFiles[item.key]))
                    .map((item) => {
                      const imgDataUrl = reviewingDriver.kycFiles[item.key];
                      return (
                        <button
                          key={item.key}
                          type="button"
                          onClick={() => setPreviewDoc({ label: item.label, url: imgDataUrl })}
                          className="group text-left border border-border rounded-xl overflow-hidden bg-muted/40 hover:border-primary transition-colors block w-full"
                        >
                          <div className="aspect-video bg-muted flex items-center justify-center overflow-hidden">
                            {imgDataUrl.startsWith("data:image/") ? (
                              <img
                                src={imgDataUrl}
                                alt={item.label}
                                className="w-full h-full object-cover group-hover:scale-105 transition-transform"
                              />
                            ) : (
                              <FileText className="w-6 h-6 text-muted-foreground" />
                            )}
                          </div>
                          <div className="p-1.5 text-[10px] font-bold text-foreground flex items-center justify-between">
                            <span>{item.label}</span>
                            <ExternalLink className="w-3 h-3 text-primary" />
                          </div>
                        </button>
                      );
                    })}
                </div>
              ) : (
                <p className="text-xs text-muted-foreground bg-muted/40 p-3 rounded-xl border border-dashed border-border">
                  No vehicle photos or document scans uploaded by this driver yet.
                </p>
              )}
            </div>

            {/* NVIDIA AI Vehicle & Document Verification Card */}
            <div className="bg-primary/5 border border-primary/20 rounded-2xl p-4 space-y-3">
              <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2">
                <div>
                  <h4 className="text-xs font-black uppercase text-foreground flex items-center gap-1.5">
                    <Sparkles className="w-4 h-4 text-primary" />
                    <span>NVIDIA AI Vehicle & Document Analysis</span>
                  </h4>
                  <p className="text-[11px] text-muted-foreground font-medium">
                    Inspects car category, commercial yellow plate, RC, Insurance & DL expiry.
                  </p>
                </div>

                {aiSettings.hasNvidiaApiKey ? (
                  <button
                    type="button"
                    disabled={runningAiVerify}
                    onClick={() => handleRunAiVerification(reviewingDriver.id)}
                    className="px-3.5 py-2 rounded-xl bg-primary hover:bg-primary/95 disabled:opacity-50 text-primary-foreground font-black text-xs flex items-center justify-center gap-1.5 shadow-sm shrink-0"
                  >
                    {runningAiVerify ? (
                      <>
                        <RefreshCw className="w-3.5 h-3.5 animate-spin" />
                        <span>Analyzing Photos...</span>
                      </>
                    ) : (
                      <>
                        <Sparkles className="w-3.5 h-3.5" />
                        <span>
                          {reviewingDriver.aiVerificationStatus && reviewingDriver.aiVerificationStatus !== "not_run"
                            ? "Re-run AI Check"
                            : "Run AI Vehicle Check"}
                        </span>
                      </>
                    )}
                  </button>
                ) : (
                  <button
                    type="button"
                    onClick={() => {
                      setReviewingDriver(null);
                      setActiveTab("settings");
                    }}
                    className="px-3.5 py-2 rounded-xl bg-amber-500 hover:bg-amber-600 text-white font-black text-xs flex items-center justify-center gap-1.5 shadow-sm shrink-0"
                  >
                    <KeyRound className="w-3.5 h-3.5" />
                    <span>Add NVIDIA API Key</span>
                  </button>
                )}
              </div>

              {reviewingDriver.aiVerificationStatus && reviewingDriver.aiVerificationStatus !== "not_run" && (
                <div className="space-y-2.5 pt-2 border-t border-primary/15 text-xs">
                  <div className="flex items-center justify-between">
                    <span
                      className={`px-2.5 py-0.5 rounded-full text-[10px] font-black uppercase ${
                        reviewingDriver.aiVerificationStatus === "verified"
                          ? "bg-green-500/15 text-green-700"
                          : reviewingDriver.aiVerificationStatus === "flagged"
                          ? "bg-amber-500/15 text-amber-700"
                          : "bg-destructive/15 text-destructive"
                      }`}
                    >
                      Status: {reviewingDriver.aiVerificationStatus}
                    </span>
                    {reviewingDriver.aiVerificationScore != null && (
                      <span className="font-black text-sm text-foreground">
                        AI Score: <span className="text-primary">{reviewingDriver.aiVerificationScore}/100</span>
                      </span>
                    )}
                  </div>

                  {reviewingDriver.aiVerificationReport?.summary && (
                    <p className="text-xs font-semibold text-foreground bg-background/80 p-2.5 rounded-xl border border-border">
                      {reviewingDriver.aiVerificationReport.summary}
                    </p>
                  )}

                  {Array.isArray(reviewingDriver.aiVerificationReport?.checks) &&
                    reviewingDriver.aiVerificationReport.checks.length > 0 && (
                      <div className="space-y-1.5">
                        {reviewingDriver.aiVerificationReport.checks.map((chk, idx) => (
                          <div
                            key={idx}
                            className="flex items-start gap-2 bg-background/80 p-2 rounded-xl border border-border/60 text-[11px]"
                          >
                            {chk.status === "pass" ? (
                              <CheckCircle2 className="w-3.5 h-3.5 text-green-600 shrink-0 mt-0.5" />
                            ) : chk.status === "fail" ? (
                              <AlertCircle className="w-3.5 h-3.5 text-destructive shrink-0 mt-0.5" />
                            ) : (
                              <AlertTriangle className="w-3.5 h-3.5 text-amber-500 shrink-0 mt-0.5" />
                            )}
                            <div>
                              <span className="font-black text-foreground">{chk.label}: </span>
                              <span className="text-muted-foreground">{chk.detail}</span>
                            </div>
                          </div>
                        ))}
                      </div>
                    )}
                </div>
              )}
            </div>

            {/* Admin Reviewer Notes */}
            <div>
              <label className="block text-xs font-black uppercase text-muted-foreground mb-1">
                Dispatch Reviewer Notes
              </label>
              <textarea
                rows={2}
                placeholder="Add notes for this driver (e.g. DL verified with transport department, clean record)..."
                value={reviewNotes}
                onChange={(e) => setReviewNotes(e.target.value)}
                className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-semibold resize-none"
              />
            </div>

            {/* Approval / Rejection Actions */}
            <div className="pt-2 flex flex-col sm:flex-row gap-2">
              <button
                type="button"
                disabled={savingReview}
                onClick={() => handleReviewDriver(reviewingDriver.id, false, "rejected")}
                className="flex-1 py-2.5 rounded-xl border border-destructive text-destructive font-black text-xs hover:bg-destructive/10 transition-colors"
              >
                Reject / Request Resubmission
              </button>

              <button
                type="button"
                disabled={savingReview}
                onClick={() => handleReviewDriver(reviewingDriver.id, true, "active")}
                className="flex-1 py-2.5 rounded-xl bg-green-600 hover:bg-green-700 text-white font-black text-xs shadow-md shadow-green-600/20 transition-all flex items-center justify-center gap-1.5"
              >
                <CheckCircle2 className="w-4 h-4" />
                <span>Approve & Activate Driver</span>
              </button>
            </div>
          </div>
        </div>
      )}

      {/* ============================================================== */}
      {/* MODAL 5: PARTNER & AGGREGATOR RIDE IMPORT (MMT/GOIBIBO/B2B/CSV) */}
      {/* ============================================================== */}
      {partnerModalOpen && (
        <div className="fixed inset-0 z-50 bg-black/60 backdrop-blur-sm flex items-center justify-center p-3 sm:p-4 overflow-y-auto">
          <div className="bg-card border border-border rounded-3xl w-full max-w-2xl p-5 sm:p-6 shadow-2xl animate-fade-in space-y-4 my-6">
            <div className="flex items-center justify-between border-b border-border pb-3">
              <div>
                <h3 className="text-base font-black text-foreground flex items-center gap-2">
                  <ClipboardPaste className="w-5 h-5 text-primary" />
                  <span>Import / Add Partner Ride</span>
                </h3>
                <p className="text-[11px] text-muted-foreground font-semibold">
                  Centralize MakeMyTrip, Goibibo, Savaari, B2B Agent, and Phone/WhatsApp rides in one dispatch board.
                </p>
              </div>
              <button
                type="button"
                onClick={() => setPartnerModalOpen(false)}
                className="p-1.5 rounded-lg text-muted-foreground hover:text-foreground hover:bg-muted"
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            {/* Mode Switcher */}
            <div className="flex bg-muted p-1 rounded-xl gap-1">
              {[
                { id: "paste", label: "Smart Paste SMS / WA", icon: ClipboardPaste },
                { id: "manual", label: "Manual Partner Entry", icon: Plus },
                { id: "csv", label: "Upload CSV Batch", icon: Upload },
              ].map((m) => {
                const Icon = m.icon;
                return (
                  <button
                    key={m.id}
                    type="button"
                    onClick={() => setPartnerImportMode(m.id)}
                    className={`flex-1 py-2 px-3 rounded-lg text-xs font-black flex items-center justify-center gap-1.5 transition-all ${
                      partnerImportMode === m.id
                        ? "bg-card text-foreground shadow-sm"
                        : "text-muted-foreground hover:text-foreground"
                    }`}
                  >
                    <Icon className="w-3.5 h-3.5" />
                    <span>{m.label}</span>
                  </button>
                );
              })}
            </div>

            <form onSubmit={handleSubmitPartnerImport} className="space-y-4">
              {partnerImportMode === "paste" && (
                <div className="bg-muted/50 border border-border rounded-2xl p-3.5 space-y-2.5">
                  <label className="block text-[11px] font-black uppercase text-muted-foreground">
                    Paste Partner Booking Message (MMT / Goibibo / B2B WhatsApp)
                  </label>
                  <textarea
                    rows={4}
                    value={partnerRawText}
                    onChange={(e) => setPartnerRawText(e.target.value)}
                    placeholder={`Example:\nMMT Booking ID: MMT849201\nGuest: Ramesh Kumar 9876543210\nPickup: Pondicherry\nDrop: Chennai Airport\nDate: 2026-12-10 06:30 AM\nCab: Sedan Fare: ₹2500 Bata: ₹400`}
                    className="w-full px-3 py-2 bg-background border border-border rounded-xl text-xs font-mono"
                  />
                  <button
                    type="button"
                    disabled={parsingPartnerText}
                    onClick={handleParsePartnerText}
                    className="px-4 py-2 rounded-xl bg-primary/15 hover:bg-primary/25 text-primary text-xs font-black flex items-center gap-1.5"
                  >
                    <Sparkles className="w-3.5 h-3.5" />
                    <span>{parsingPartnerText ? "Extracting..." : "Extract Ride Fields"}</span>
                  </button>
                </div>
              )}

              {partnerImportMode === "csv" ? (
                <div className="space-y-3">
                  <div className="bg-muted/50 border border-dashed border-border rounded-2xl p-4 text-center space-y-2">
                    <Upload className="w-6 h-6 mx-auto text-primary" />
                    <p className="text-xs font-bold text-foreground">
                      Select CSV file (columns: Source, Ref, Customer, Phone, Pickup, Drop, Date, Time, Vehicle, BaseFare, Allowance, Toll)
                    </p>
                    <input
                      type="file"
                      accept=".csv,text/csv"
                      onChange={handlePartnerCsvFile}
                      className="text-xs font-semibold mx-auto block"
                    />
                  </div>
                  {partnerCsvRows.length > 0 && (
                    <div className="max-h-48 overflow-y-auto border border-border rounded-xl">
                      <table className="w-full text-left text-[11px]">
                        <thead className="bg-muted font-black uppercase">
                          <tr>
                            <th className="p-2">Source</th>
                            <th className="p-2">Customer</th>
                            <th className="p-2">Route</th>
                            <th className="p-2">Date</th>
                            <th className="p-2">Fare</th>
                          </tr>
                        </thead>
                        <tbody className="divide-y divide-border">
                          {partnerCsvRows.map((r, idx) => (
                            <tr key={idx}>
                              <td className="p-2 font-bold">{r.source}</td>
                              <td className="p-2">{r.customerName} ({r.customerPhone})</td>
                              <td className="p-2">{r.pickup} ➔ {r.drop}</td>
                              <td className="p-2">{r.travelDate}</td>
                              <td className="p-2 font-black text-primary">{formatInr(r.baseFare + r.driverAllowance + r.tollCharges + r.otherCharges)}</td>
                            </tr>
                          ))}
                        </tbody>
                      </table>
                    </div>
                  )}
                </div>
              ) : (
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 text-xs">
                  <div>
                    <label className="block font-bold uppercase text-muted-foreground mb-1">Partner Source *</label>
                    <select
                      value={partnerForm.source}
                      onChange={(e) => setPartnerForm({ ...partnerForm, source: e.target.value })}
                      className="w-full px-3 py-2 bg-background border border-border rounded-xl font-bold"
                    >
                      {SOURCE_OPTIONS.filter((s) => s.value !== "all").map((s) => (
                        <option key={s.value} value={s.value}>{s.label}</option>
                      ))}
                    </select>
                  </div>
                  <div>
                    <label className="block font-bold uppercase text-muted-foreground mb-1">External Ref ID</label>
                    <input
                      type="text"
                      placeholder="MMT-123456"
                      value={partnerForm.externalBookingRef}
                      onChange={(e) => setPartnerForm({ ...partnerForm, externalBookingRef: e.target.value })}
                      className="w-full px-3 py-2 bg-background border border-border rounded-xl font-bold"
                    />
                  </div>
                  <div>
                    <label className="block font-bold uppercase text-muted-foreground mb-1">Customer Name</label>
                    <input
                      type="text"
                      placeholder="Guest Name"
                      value={partnerForm.customerName}
                      onChange={(e) => setPartnerForm({ ...partnerForm, customerName: e.target.value })}
                      className="w-full px-3 py-2 bg-background border border-border rounded-xl font-bold"
                    />
                  </div>
                  <div>
                    <label className="block font-bold uppercase text-muted-foreground mb-1">Customer Phone</label>
                    <input
                      type="text"
                      placeholder="9876543210"
                      value={partnerForm.customerPhone}
                      onChange={(e) => setPartnerForm({ ...partnerForm, customerPhone: e.target.value })}
                      className="w-full px-3 py-2 bg-background border border-border rounded-xl font-bold"
                    />
                  </div>
                  <div>
                    <label className="block font-bold uppercase text-muted-foreground mb-1">Pickup Location *</label>
                    <input
                      type="text"
                      required
                      placeholder="Pondicherry"
                      value={partnerForm.pickup}
                      onChange={(e) => setPartnerForm({ ...partnerForm, pickup: e.target.value })}
                      className="w-full px-3 py-2 bg-background border border-border rounded-xl font-bold"
                    />
                  </div>
                  <div>
                    <label className="block font-bold uppercase text-muted-foreground mb-1">Drop Location *</label>
                    <input
                      type="text"
                      required
                      placeholder="Chennai Airport"
                      value={partnerForm.drop}
                      onChange={(e) => setPartnerForm({ ...partnerForm, drop: e.target.value })}
                      className="w-full px-3 py-2 bg-background border border-border rounded-xl font-bold"
                    />
                  </div>
                  <div className="grid grid-cols-2 gap-2">
                    <div>
                      <label className="block font-bold uppercase text-muted-foreground mb-1">Date</label>
                      <input
                        type="date"
                        value={partnerForm.travelDate}
                        onChange={(e) => setPartnerForm({ ...partnerForm, travelDate: e.target.value })}
                        className="w-full px-2.5 py-2 bg-background border border-border rounded-xl font-bold"
                      />
                    </div>
                    <div>
                      <label className="block font-bold uppercase text-muted-foreground mb-1">Time</label>
                      <input
                        type="text"
                        value={partnerForm.preferredTime}
                        onChange={(e) => setPartnerForm({ ...partnerForm, preferredTime: e.target.value })}
                        className="w-full px-2.5 py-2 bg-background border border-border rounded-xl font-bold"
                      />
                    </div>
                  </div>
                  <div className="grid grid-cols-2 gap-2">
                    <div>
                      <label className="block font-bold uppercase text-muted-foreground mb-1">Trip Type</label>
                      <select
                        value={partnerForm.tripType}
                        onChange={(e) => setPartnerForm({ ...partnerForm, tripType: e.target.value })}
                        className="w-full px-2.5 py-2 bg-background border border-border rounded-xl font-bold"
                      >
                        <option value="oneway">One-Way</option>
                        <option value="round">Round Trip</option>
                      </select>
                    </div>
                    <div>
                      <label className="block font-bold uppercase text-muted-foreground mb-1">Vehicle</label>
                      <select
                        value={partnerForm.vehicleType}
                        onChange={(e) => setPartnerForm({ ...partnerForm, vehicleType: e.target.value })}
                        className="w-full px-2.5 py-2 bg-background border border-border rounded-xl font-bold"
                      >
                        <option value="sedan">Sedan</option>
                        <option value="muv">MUV / Ertiga</option>
                        <option value="innova">Innova</option>
                        <option value="crysta">Crysta</option>
                      </select>
                    </div>
                  </div>
                  <div className="grid grid-cols-4 gap-2 sm:col-span-2">
                    <div>
                      <label className="block font-bold uppercase text-muted-foreground mb-1">Base (₹)</label>
                      <input
                        type="number"
                        value={partnerForm.baseFare}
                        onChange={(e) => setPartnerForm({ ...partnerForm, baseFare: roundVal(e.target.value) })}
                        className="w-full px-2 py-2 bg-background border border-border rounded-xl font-bold"
                      />
                    </div>
                    <div>
                      <label className="block font-bold uppercase text-muted-foreground mb-1">Bata (₹)</label>
                      <input
                        type="number"
                        value={partnerForm.driverAllowance}
                        onChange={(e) => setPartnerForm({ ...partnerForm, driverAllowance: roundVal(e.target.value) })}
                        className="w-full px-2 py-2 bg-background border border-border rounded-xl font-bold"
                      />
                    </div>
                    <div>
                      <label className="block font-bold uppercase text-muted-foreground mb-1">Toll (₹)</label>
                      <input
                        type="number"
                        value={partnerForm.tollCharges}
                        onChange={(e) => setPartnerForm({ ...partnerForm, tollCharges: roundVal(e.target.value) })}
                        className="w-full px-2 py-2 bg-background border border-border rounded-xl font-bold"
                      />
                    </div>
                    <div>
                      <label className="block font-bold uppercase text-muted-foreground mb-1">Comm (₹)</label>
                      <input
                        type="number"
                        value={partnerForm.partnerCommission}
                        onChange={(e) => setPartnerForm({ ...partnerForm, partnerCommission: roundVal(e.target.value) })}
                        className="w-full px-2 py-2 bg-background border border-border rounded-xl font-bold"
                      />
                    </div>
                  </div>
                </div>
              )}

              <div className="pt-2 flex gap-3 border-t border-border">
                <button
                  type="button"
                  onClick={() => setPartnerModalOpen(false)}
                  className="w-1/3 py-2.5 rounded-xl border border-border text-foreground font-bold text-xs"
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  disabled={importingPartner}
                  className="w-2/3 py-2.5 rounded-xl bg-primary text-primary-foreground font-black text-xs shadow-md flex items-center justify-center gap-1.5"
                >
                  <CheckCircle2 className="w-4 h-4" />
                  <span>
                    {importingPartner
                      ? "Importing..."
                      : partnerImportMode === "csv"
                      ? `Import ${partnerCsvRows.length} CSV Rides`
                      : "Import & Dispatch Ride"}
                  </span>
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* INLINE LIGHTBOX FOR BASE64 KYC IMAGE PREVIEW */}
      {previewDoc && (
        <div
          className="fixed inset-0 z-[60] bg-black/80 backdrop-blur-sm flex items-center justify-center p-4"
          onClick={() => setPreviewDoc(null)}
        >
          <div
            className="bg-card border border-border rounded-2xl p-3 max-w-2xl w-full shadow-2xl space-y-2"
            onClick={(e) => e.stopPropagation()}
          >
            <div className="flex items-center justify-between px-1">
              <span className="text-xs font-black uppercase text-foreground">{previewDoc.label}</span>
              <button
                type="button"
                onClick={() => setPreviewDoc(null)}
                className="p-1 text-muted-foreground hover:text-foreground rounded-lg"
              >
                <X className="w-4 h-4" />
              </button>
            </div>
            <div className="bg-black/90 rounded-xl overflow-hidden flex items-center justify-center max-h-[75vh]">
              <img
                src={previewDoc.url}
                alt={previewDoc.label}
                className="max-h-[75vh] w-auto object-contain"
              />
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
