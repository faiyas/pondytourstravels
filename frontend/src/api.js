/**
 * Pondy Tours & Travels - Centralized Backend API Client
 * Connects the React Frontend to the Django REST Backend
 */

const API_BASE =
  (import.meta.env.VITE_API_BASE_URL && import.meta.env.VITE_API_BASE_URL.trim() !== "")
    ? import.meta.env.VITE_API_BASE_URL.replace(/\/+$/, "")
    : "";

/**
 * Emit global server/database connection error event for ServerErrorModal
 */
export function emitServerError(detail = {}) {
  if (typeof window !== "undefined") {
    window.dispatchEvent(new CustomEvent("pondy:server-error", { detail }));
  }
}

/**
 * Fetch wrapper that automatically surfaces 5xx / network errors to Admin contact popup
 */
async function safeFetch(url, options = {}) {
  try {
    const res = await fetch(url, options);
    if (res.status >= 500) {
      let msg = "Database or backend server error occurred.";
      try {
        const clone = res.clone();
        const body = await clone.json();
        if (body?.error) msg = body.error;
      } catch {
        // non-JSON 502/503 HTML response
      }
      emitServerError({ status: res.status, message: msg });
    }
    return res;
  } catch (err) {
    emitServerError({
      status: "OFFLINE",
      message: "Unable to connect to Pondy Tours Server. Please check your internet connection or contact Admin.",
    });
    throw err;
  }
}

/**
 * Fetch live pricing matrix strictly from PostgreSQL (no hardcoded fallback)
 */
export async function getPricingMatrix() {
  try {
    const res = await safeFetch(`${API_BASE}/api/pricing/`, {
      headers: { "Content-Type": "application/json" },
    });
    const data = await res.json();
    if (!res.ok || data?.serverError) return null;
    return data;
  } catch (err) {
    console.error("Live pricing API error:", err);
    return null;
  }
}

/**
 * Fetch public SiteSetting configuration strictly from PostgreSQL
 */
export async function fetchPublicConfig() {
  try {
    const res = await safeFetch(`${API_BASE}/api/config/public/`, {
      headers: { "Content-Type": "application/json" },
    });
    if (!res.ok) return null;
    return await res.json();
  } catch {
    return null;
  }
}

/**
 * Save new lead / booking enquiry to Django PostgreSQL database
 */
export async function createLeadEnquiry(payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/leads/enquiry/`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
    const data = await res.json();
    if (!res.ok) {
      throw new Error(data.error || "Failed to save enquiry in database");
    }
    return data;
  } catch (err) {
    console.error("Lead creation error:", err);
    return { success: false, error: err.message };
  }
}

/**
 * Track WhatsApp button click event for a specific lead
 */
export async function markWhatsAppClicked(leadId) {
  if (!leadId) return;
  try {
    await safeFetch(`${API_BASE}/api/leads/${leadId}/whatsapp-click/`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
    });
  } catch (err) {
    console.warn("Telemetry error for WhatsApp click:", err);
  }
}

/**
 * Track telemetry events (phone calls, page views, floating buttons)
 */
export async function trackAnalyticsEvent(eventType, pagePath = window.location.pathname, metadata = {}) {
  try {
    await safeFetch(`${API_BASE}/api/analytics/track/`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        event_type: eventType,
        page_path: pagePath,
        metadata: metadata,
      }),
    });
  } catch (err) {
    // Fail silently so it never breaks user interaction
  }
}

// ============================================================================
// ADMIN DASHBOARD & AUTHENTICATION API
// ============================================================================

export function getAdminToken() {
  return localStorage.getItem("pondy_admin_token");
}

export function setAdminSession(token, user) {
  localStorage.setItem("pondy_admin_token", token);
  localStorage.setItem("pondy_admin_user", JSON.stringify(user));
}

export function clearAdminSession() {
  localStorage.removeItem("pondy_admin_token");
  localStorage.removeItem("pondy_admin_user");
}

export function getAdminUser() {
  try {
    const raw = localStorage.getItem("pondy_admin_user");
    return raw ? JSON.parse(raw) : null;
  } catch {
    return null;
  }
}

export function isAdminLoggedIn() {
  return !!getAdminToken();
}

function getAuthHeaders() {
  const token = getAdminToken();
  return {
    "Content-Type": "application/json",
    ...(token ? { Authorization: `Token ${token}` } : {}),
  };
}

export async function adminLogin(username, password) {
  try {
    const res = await safeFetch(`${API_BASE}/api/auth/login/`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ username, password }),
    });
    const data = await res.json();
    if (!res.ok || !data.success) {
      throw new Error(data.error || "Login failed");
    }
    setAdminSession(data.token, data.user);
    return data;
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function fetchAdminStats() {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/stats/`, {
      headers: getAuthHeaders(),
    });
    if (!res.ok) throw new Error("Failed to load dashboard metrics");
    return await res.json();
  } catch (err) {
    console.error("fetchAdminStats error:", err);
    return null;
  }
}

export async function fetchAdminLeads(status = "all", search = "", source = "all") {
  try {
    const url = new URL(`${API_BASE}/api/admin/leads/`, window.location.origin);
    if (status) url.searchParams.set("status", status);
    if (search) url.searchParams.set("search", search);
    if (source && source !== "all") url.searchParams.set("source", source);

    const res = await fetch(url.toString(), {
      headers: getAuthHeaders(),
    });
    if (!res.ok) throw new Error("Failed to load customer enquiries");
    const data = await res.json();
    return data.leads || [];
  } catch (err) {
    console.error("fetchAdminLeads error:", err);
    return [];
  }
}

export async function updateLeadStatus(leadId, newStatus) {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/leads/${leadId}/`, {
      method: "PATCH",
      headers: getAuthHeaders(),
      body: JSON.stringify({ status: newStatus }),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function convertLeadToBooking(leadId) {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/leads/${leadId}/convert/`, {
      method: "POST",
      headers: getAuthHeaders(),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function fetchAdminBookings(status = "all", source = "all", travelDate = "") {
  try {
    const url = new URL(`${API_BASE}/api/admin/bookings/`, window.location.origin);
    if (status) url.searchParams.set("status", status);
    if (source && source !== "all") url.searchParams.set("source", source);
    if (travelDate) url.searchParams.set("travelDate", travelDate);

    const res = await safeFetch(url.toString(), {
      headers: getAuthHeaders(),
    });
    if (!res.ok) throw new Error("Failed to load booking vouchers");
    const data = await res.json();
    return data.bookings || [];
  } catch (err) {
    console.error("fetchAdminBookings error:", err);
    return [];
  }
}

export async function updateBookingDetails(bookingDbId, payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/bookings/${bookingDbId}/`, {
      method: "PATCH",
      headers: getAuthHeaders(),
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function fetchAdminPricing() {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/pricing/`, {
      headers: getAuthHeaders(),
    });
    if (!res.ok) throw new Error("Failed to fetch vehicle pricing");
    const data = await res.json();
    return data.pricing || [];
  } catch (err) {
    console.error("fetchAdminPricing error:", err);
    return [];
  }
}

export async function saveAdminPricing(pricingList) {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/pricing/`, {
      method: "PUT",
      headers: getAuthHeaders(),
      body: JSON.stringify({ pricing: pricingList }),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

// ============================================================================
// DRIVERS API
// ============================================================================

export async function fetchAdminDrivers() {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/drivers/`, {
      headers: getAuthHeaders(),
    });
    if (!res.ok) throw new Error("Failed to fetch drivers");
    const data = await res.json();
    return data.drivers || [];
  } catch (err) {
    console.error("fetchAdminDrivers error:", err);
    return [];
  }
}

export async function createAdminDriver(payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/drivers/`, {
      method: "POST",
      headers: getAuthHeaders(),
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function updateAdminDriver(driverId, payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/drivers/${driverId}/`, {
      method: "PATCH",
      headers: getAuthHeaders(),
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function deleteAdminDriver(driverId) {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/drivers/${driverId}/`, {
      method: "DELETE",
      headers: getAuthHeaders(),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function runAdminDriverAiVerify(driverId) {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/drivers/${driverId}/ai-verify/`, {
      method: "POST",
      headers: getAuthHeaders(),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function fetchAdminSettings() {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/settings/`, {
      headers: getAuthHeaders(),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function updateAdminSettings(payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/settings/`, {
      method: "PATCH",
      headers: getAuthHeaders(),
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

// ============================================================================
// VEHICLES API
// ============================================================================

export async function fetchAdminVehicles() {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/vehicles/`, {
      headers: getAuthHeaders(),
    });
    if (!res.ok) throw new Error("Failed to fetch vehicles");
    const data = await res.json();
    return data.vehicles || [];
  } catch (err) {
    console.error("fetchAdminVehicles error:", err);
    return [];
  }
}

export async function fetchAdminFleetData() {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/vehicles/`, {
      headers: getAuthHeaders(),
    });
    if (!res.ok) throw new Error("Failed to fetch fleet vehicles");
    return await res.json();
  } catch (err) {
    console.error("fetchAdminFleetData error:", err);
    return { vehicles: [], expirySummary: { expiredCount: 0, expiringSoonCount: 0, compliantCount: 0, totalCount: 0 } };
  }
}

export async function parsePartnerRideText(text) {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/bookings/parse-text/`, {
      method: "POST",
      headers: getAuthHeaders(),
      body: JSON.stringify({ text }),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function importPartnerBookings(payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/bookings/import/`, {
      method: "POST",
      headers: getAuthHeaders(),
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function createAdminVehicle(payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/vehicles/`, {
      method: "POST",
      headers: getAuthHeaders(),
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function updateAdminVehicle(vehicleId, payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/vehicles/${vehicleId}/`, {
      method: "PATCH",
      headers: getAuthHeaders(),
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function deleteAdminVehicle(vehicleId) {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/vehicles/${vehicleId}/`, {
      method: "DELETE",
      headers: getAuthHeaders(),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

// ============================================================================
// REPORTS & ANALYTICS API
// ============================================================================

export async function fetchAdminReports(params = {}) {
  try {
    const url = new URL(`${API_BASE}/api/admin/reports/`, window.location.origin);
    if (params.startDate) url.searchParams.set("startDate", params.startDate);
    if (params.endDate) url.searchParams.set("endDate", params.endDate);
    if (params.source && params.source !== "all") url.searchParams.set("source", params.source);

    const res = await fetch(url.toString(), {
      headers: getAuthHeaders(),
    });
    if (!res.ok) throw new Error("Failed to fetch reports");
    const data = await res.json();
    return data;
  } catch (err) {
    console.error("fetchAdminReports error:", err);
    return null;
  }
}

export async function fetchAdminDriverLocations(onlineOnly = false) {
  try {
    const url = new URL(`${API_BASE}/api/admin/drivers/locations/`, window.location.origin);
    if (onlineOnly) url.searchParams.set("onlineOnly", "true");
    const res = await fetch(url.toString(), {
      headers: getAuthHeaders(),
    });
    return await res.json();
  } catch (err) {
    return { success: false, drivers: [], error: err.message };
  }
}

export async function downloadAdminReportsCsv(reportType = "bookings", params = {}) {
  try {
    const url = new URL(`${API_BASE}/api/admin/reports/export/`, window.location.origin);
    url.searchParams.set("type", reportType);
    if (params.startDate) url.searchParams.set("startDate", params.startDate);
    if (params.endDate) url.searchParams.set("endDate", params.endDate);
    if (params.source && params.source !== "all") url.searchParams.set("source", params.source);
    if (params.maskPii) url.searchParams.set("maskPii", "1");

    const token = getAdminToken();
    const res = await safeFetch(url.toString(), {
      headers: token ? { Authorization: `Token ${token}` } : {},
    });
    if (!res.ok) throw new Error("Failed to export CSV");

    const blob = await res.blob();
    const downloadUrl = window.URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = downloadUrl;
    const suffix = `${params.startDate || "all"}_to_${params.endDate || "all"}`;
    link.download =
      reportType === "drivers"
        ? `pondy-driver-settlement-${suffix}.csv`
        : `pondy-bookings-settlement-${suffix}.csv`;
    document.body.appendChild(link);
    link.click();
    link.remove();
    window.URL.revokeObjectURL(downloadUrl);
    return { success: true };
  } catch (err) {
    console.error("downloadAdminReportsCsv error:", err);
    return { success: false, error: err.message };
  }
}

// ============================================================================
// PONDY RIDE CIRCLE - DRIVER PORTAL CLIENT (MOBILE + PASSWORD - NO EMAIL)
// ============================================================================

export function getDriverToken() {
  return localStorage.getItem("pondy_driver_token");
}

export function setDriverSession(token, driver) {
  localStorage.setItem("pondy_driver_token", token);
  localStorage.setItem("pondy_driver_user", JSON.stringify(driver));
}

export function clearDriverSession() {
  localStorage.removeItem("pondy_driver_token");
  localStorage.removeItem("pondy_driver_user");
}

export function getDriverUser() {
  try {
    const raw = localStorage.getItem("pondy_driver_user");
    return raw ? JSON.parse(raw) : null;
  } catch {
    return null;
  }
}

export function isDriverLoggedIn() {
  return !!getDriverToken();
}

function getDriverAuthHeaders() {
  const token = getDriverToken();
  return {
    "Content-Type": "application/json",
    ...(token ? { "Authorization": `Bearer ${token}`, "Driver-Token": token } : {}),
  };
}

export async function driverRegister(payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/driver/register/`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function driverLogin(payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/driver/login/`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function driverResetPassword(payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/driver/reset-password/`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function fetchDriverProfile() {
  try {
    const res = await safeFetch(`${API_BASE}/api/driver/profile/`, {
      headers: getDriverAuthHeaders(),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function updateDriverProfile(payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/driver/profile/update/`, {
      method: "POST",
      headers: getDriverAuthHeaders(),
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function submitDriverDocuments(payload, kycFiles = {}) {
  try {
    const cleanFiles = {};
    if (kycFiles && typeof kycFiles === "object") {
      Object.entries(kycFiles).forEach(([k, val]) => {
        if (typeof val === "string" && val.startsWith("data:")) {
          cleanFiles[k] = val;
        }
      });
    }

    const res = await safeFetch(`${API_BASE}/api/driver/documents/submit/`, {
      method: "POST",
      headers: getDriverAuthHeaders(),
      body: JSON.stringify({
        ...payload,
        kycFiles: cleanFiles,
      }),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function fetchDriverDuties() {
  try {
    const res = await safeFetch(`${API_BASE}/api/driver/duties/`, {
      headers: getDriverAuthHeaders(),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message, duties: [] };
  }
}

export async function updateDriverDutyStatus(dutyId, newStatus, extraPayload = {}) {
  try {
    const res = await safeFetch(`${API_BASE}/api/driver/duties/${dutyId}/status/`, {
      method: "POST",
      headers: getDriverAuthHeaders(),
      body: JSON.stringify({ status: newStatus, ...extraPayload }),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function updateDriverLiveLocation(payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/driver/location/`, {
      method: "POST",
      headers: getDriverAuthHeaders(),
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

// ============================================================================
// CUSTOMER AUTHENTICATION (MOBILE + PASSWORD - NO EMAIL DEPENDENCY)
// ============================================================================

export function getCustomerToken() {
  return localStorage.getItem("pondy_customer_token");
}

export function setCustomerSession(token, customer) {
  localStorage.setItem("pondy_customer_token", token);
  localStorage.setItem("pondy_customer_user", JSON.stringify(customer));
}

export function clearCustomerSession() {
  localStorage.removeItem("pondy_customer_token");
  localStorage.removeItem("pondy_customer_user");
}

export function isCustomerLoggedIn() {
  return !!getCustomerToken();
}

export function getCustomerUser() {
  try {
    return JSON.parse(localStorage.getItem("pondy_customer_user"));
  } catch {
    return null;
  }
}

export async function customerRegister(payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/customer/register/`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function customerLogin(payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/customer/login/`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function customerResetPassword(payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/customer/reset-password/`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

function getCustomerAuthHeaders() {
  const token = getCustomerToken();
  return {
    "Content-Type": "application/json",
    ...(token ? { "Authorization": `Bearer ${token}`, "Customer-Token": token } : {}),
  };
}

export async function fetchCustomerBookings() {
  try {
    const res = await safeFetch(`${API_BASE}/api/customer/bookings/`, {
      headers: getCustomerAuthHeaders(),
    });
    return await res.json();
  } catch (err) {
    return { success: false, trips: [] };
  }
}

export async function customerCancelBooking(bookingId, reason) {
  try {
    const res = await safeFetch(`${API_BASE}/api/customer/bookings/${bookingId}/cancel/`, {
      method: "POST",
      headers: getCustomerAuthHeaders(),
      body: JSON.stringify({ reason }),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function customerSubmitFeedback(bookingId, rating, feedback) {
  try {
    const res = await safeFetch(`${API_BASE}/api/customer/bookings/${bookingId}/feedback/`, {
      method: "POST",
      headers: getCustomerAuthHeaders(),
      body: JSON.stringify({ rating, feedback }),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function trackCustomerDriverLocation(bookingId) {
  try {
    const res = await safeFetch(`${API_BASE}/api/customer/bookings/${bookingId}/track/`, {
      headers: getCustomerAuthHeaders(),
    });
    return await res.json();
  } catch (err) {
    return { success: false, canTrack: false, error: err.message };
  }
}

export async function fetchCustomerProfile() {
  try {
    const res = await safeFetch(`${API_BASE}/api/customer/profile/`, {
      headers: getCustomerAuthHeaders(),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function updateCustomerProfile(payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/customer/profile/`, {
      method: "PATCH",
      headers: getCustomerAuthHeaders(),
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function deleteCustomerAccount(payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/customer/profile/`, {
      method: "DELETE",
      headers: getCustomerAuthHeaders(),
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function fetchAdminCustomers(search = "") {
  try {
    const url = new URL(`${API_BASE}/api/admin/customers/`, window.location.origin);
    if (search) url.searchParams.set("search", search);
    const res = await safeFetch(url.toString(), { headers: getAuthHeaders() });
    if (!res.ok) return [];
    const data = await res.json();
    return Array.isArray(data?.customers) ? data.customers : [];
  } catch {
    return [];
  }
}

export async function resetAdminCustomerPassword(customerId, newPassword) {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/customers/${customerId}/reset-password/`, {
      method: "POST",
      headers: getAuthHeaders(),
      body: JSON.stringify({ newPassword }),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function adminActAsDriver(payload = {}) {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/act-as-driver/`, {
      method: "POST",
      headers: getAuthHeaders(),
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function submitBookingCorrection(bookingId, payload) {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/bookings/${bookingId}/correction/`, {
      method: "POST",
      headers: getAuthHeaders(),
      body: JSON.stringify(payload),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function fetchAdminDriverKycDocuments(driverId) {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/drivers/${driverId}/kyc-documents/`, {
      headers: getAuthHeaders(),
    });
    return await res.json();
  } catch (err) {
    return { success: false, error: err.message };
  }
}

export async function fetchAdminActivityLogs() {
  try {
    const res = await safeFetch(`${API_BASE}/api/admin/activity-logs/`, {
      headers: getAuthHeaders(),
    });
    if (!res.ok) return [];
    const data = await res.json();
    return Array.isArray(data?.logs) ? data.logs : [];
  } catch {
    return [];
  }
}

export async function fetchNotifications(role) {
  try {
    const headers =
      role === "admin"
        ? getAuthHeaders()
        : role === "driver"
        ? getDriverAuthHeaders()
        : getCustomerAuthHeaders();
    const res = await safeFetch(`${API_BASE}/api/notifications/`, { headers });
    return await res.json();
  } catch {
    return { success: false, unreadCount: 0, notifications: [] };
  }
}

export async function markNotificationsRead(role, id = null) {
  try {
    const headers =
      role === "admin"
        ? getAuthHeaders()
        : role === "driver"
        ? getDriverAuthHeaders()
        : getCustomerAuthHeaders();
    const res = await safeFetch(`${API_BASE}/api/notifications/mark-read/`, {
      method: "POST",
      headers,
      body: JSON.stringify(id ? { id } : {}),
    });
    return await res.json();
  } catch {
    return { success: false };
  }
}

export async function searchLocationPlaces(query) {
  const q = String(query || "").trim();
  if (q.length < 2) return [];
  try {
    const url = new URL(`${API_BASE}/api/location/search/`, window.location.origin);
    url.searchParams.set("q", q);
    const res = await safeFetch(url.toString());
    const data = await res.json();
    return Array.isArray(data?.suggestions) ? data.suggestions : [];
  } catch {
    return [];
  }
}

export async function reverseGeocodeLocation(lat, lon) {
  try {
    const url = new URL(`${API_BASE}/api/location/reverse/`, window.location.origin);
    url.searchParams.set("lat", String(lat));
    url.searchParams.set("lon", String(lon));
    const res = await safeFetch(url.toString());
    return await res.json();
  } catch {
    return { success: false };
  }
}

export async function calculateRouteDistance({
  pickupLat,
  pickupLon,
  dropLat,
  dropLon,
  pickup,
  drop,
} = {}) {
  try {
    const url = new URL(`${API_BASE}/api/location/route-distance/`, window.location.origin);
    if (pickupLat != null && pickupLon != null) {
      url.searchParams.set("pickupLat", String(pickupLat));
      url.searchParams.set("pickupLon", String(pickupLon));
    } else if (pickup) {
      url.searchParams.set("pickup", String(pickup).trim());
    }
    if (dropLat != null && dropLon != null) {
      url.searchParams.set("dropLat", String(dropLat));
      url.searchParams.set("dropLon", String(dropLon));
    } else if (drop) {
      url.searchParams.set("drop", String(drop).trim());
    }
    const res = await safeFetch(url.toString());
    return await res.json();
  } catch {
    return { success: false, error: "Unable to calculate driving distance right now." };
  }
}






