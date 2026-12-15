"""
NVIDIA NIM Vision AI Verifier for Pondy RideCircle Vehicle & KYC Documents.

Reads the NVIDIA API key & Vision Model from Admin Site Settings in PostgreSQL
(falling back to `NVIDIA_API_KEY` / `NVIDIA_VISION_MODEL` env vars) and inspects
the driver's optimized base64 vehicle photos and KYC documents via:
`https://integrate.api.nvidia.com/v1/chat/completions`
"""

import os
import re
import json
import threading
import urllib.request
import urllib.error
import datetime
from django.utils import timezone
from django.db import close_old_connections
from .kyc_crypto import decrypt_kyc_secret


DEFAULT_NVIDIA_ENDPOINT = "https://integrate.api.nvidia.com/v1/chat/completions"
DEFAULT_NVIDIA_VISION_MODEL = "meta/llama-3.2-11b-vision-instruct"

BASE64_IMAGE_PREFIX_RE = re.compile(r"^data:image/(jpeg|jpg|png|webp);base64,[A-Za-z0-9+/=\s]+$")


def get_nvidia_config():
    """
    Fetch active NVIDIA API key and vision model from Admin SiteSetting in DB,
    falling back to environment variables if not set in DB.
    """
    db_key = ""
    db_model = ""
    try:
        from website_cms.models import SiteSetting
        setting = SiteSetting.objects.first()
        if setting:
            db_key = (getattr(setting, "nvidia_api_key", "") or "").strip()
            db_model = (getattr(setting, "nvidia_vision_model", "") or "").strip()
    except Exception:
        pass

    api_key = db_key or (os.getenv("NVIDIA_API_KEY") or "").strip()
    model = db_model or (os.getenv("NVIDIA_VISION_MODEL") or DEFAULT_NVIDIA_VISION_MODEL).strip()
    endpoint = (os.getenv("NVIDIA_API_BASE_URL") or DEFAULT_NVIDIA_ENDPOINT).strip()
    return api_key, model, endpoint


def _normalize_plate(plate_str):
    """Strip spaces/hyphens for comparison (e.g. 'PY-01-AB-1234' -> 'PY01AB1234')."""
    if not plate_str:
        return ""
    return re.sub(r"[^A-Z0-9]", "", str(plate_str).upper())


def _extract_json_object(text):
    """Extract a JSON object from raw model output (handles markdown code fences)."""
    if not text:
        return None
    cleaned = text.strip()
    fence_match = re.search(r"```(?:json)?\s*(\{.*?\})\s*```", cleaned, re.DOTALL)
    if fence_match:
        cleaned = fence_match.group(1)
    else:
        brace_match = re.search(r"\{.*\}", cleaned, re.DOTALL)
        if brace_match:
            cleaned = brace_match.group(0)
    try:
        return json.loads(cleaned)
    except json.JSONDecodeError:
        return None


def _validate_base64_data_url(raw_value):
    """Validate stored optimized base64 image data URL (decrypting if encrypted) and return (data_url, skip_reason)."""
    decrypted = decrypt_kyc_secret(raw_value)
    if not decrypted or not isinstance(decrypted, str):
        return None, "not_uploaded"

    val = decrypted.strip()
    if not val:
        return None, "not_uploaded"

    if val.startswith("data:application/pdf"):
        return None, "pdf_uploaded"

    if not BASE64_IMAGE_PREFIX_RE.match(val):
        return None, "invalid_image_format"

    # Cap payload at ~2.5 MB base64 characters (~1.8 MB image)
    if len(val) > 2_500_000:
        return None, "file_too_large"

    return val, None


def _call_nvidia_vision(api_key, model, endpoint, data_url, prompt):
    """Call NVIDIA NIM OpenAI-compatible vision completion API."""
    payload = {
        "model": model,
        "messages": [
            {
                "role": "user",
                "content": [
                    {"type": "text", "text": prompt},
                    {"type": "image_url", "image_url": {"url": data_url}},
                ],
            }
        ],
        "max_tokens": 512,
        "temperature": 0.1,
    }

    req = urllib.request.Request(
        endpoint,
        data=json.dumps(payload).encode("utf-8"),
        headers={
            "Authorization": f"Bearer {api_key}",
            "Content-Type": "application/json",
            "Accept": "application/json",
            "User-Agent": "PondyRideCircle-Verifier/1.0",
        },
        method="POST",
    )

    try:
        with urllib.request.urlopen(req, timeout=25) as resp:
            body = json.loads(resp.read().decode("utf-8"))
            content = body["choices"][0]["message"]["content"]
            parsed = _extract_json_object(content)
            return {
                "ok": True,
                "parsed": parsed,
                "raw": content if parsed is None else None,
            }
    except urllib.error.HTTPError as exc:
        err_text = exc.read().decode("utf-8", errors="ignore")[:300]
        return {"ok": False, "error": f"HTTP {exc.code}: {err_text}"}
    except Exception as exc:
        return {"ok": False, "error": str(exc)}


DOCUMENT_PROMPTS = {
    "vehicle_front_photo": (
        "You are inspecting a taxi onboarding photo for an Indian cab fleet (categories: "
        "sedan like Dzire/Etios, muv like Ertiga, innova, or crysta). "
        "Return ONLY valid JSON with these keys:\n"
        '{"is_valid_vehicle_photo": true/false, '
        '"is_screenshot_or_fake": true/false, '
        '"detected_category": "sedan"|"muv"|"innova"|"crysta"|"hatchback"|"other", '
        '"detected_model_guess": "string", '
        '"plate_color": "yellow_commercial"|"white_private"|"other"|"not_visible", '
        '"plate_text": "string or null", '
        '"condition_ok": true/false, '
        '"notes": "short 1-sentence summary"}'
    ),
    "vehicle_interior_photo": (
        "You are inspecting the cabin/side interior photo of an Indian tourist taxi. "
        "Return ONLY valid JSON with these keys:\n"
        '{"is_valid_interior_photo": true/false, '
        '"cleanliness_ok": true/false, '
        '"estimated_seats": integer or null, '
        '"notes": "short 1-sentence summary"}'
    ),
    "rc_document": (
        "You are performing OCR and inspection on an Indian Vehicle Registration Certificate (RC). "
        "Return ONLY valid JSON with these keys:\n"
        '{"is_valid_rc": true/false, '
        '"registration_number": "string or null", '
        '"vehicle_class": "string or null (e.g. Motor Cab, LPV, LMV-Transport, Private)", '
        '"is_commercial_transport": true/false/null, '
        '"model_name": "string or null", '
        '"fitness_expiry": "YYYY-MM-DD or null", '
        '"notes": "short 1-sentence summary"}'
    ),
    "insurance_document": (
        "You are performing OCR on an Indian vehicle insurance certificate. "
        "Return ONLY valid JSON with these keys:\n"
        '{"is_valid_insurance": true/false, '
        '"registration_number": "string or null", '
        '"policy_expiry": "YYYY-MM-DD or null", '
        '"is_commercial_policy": true/false/null, '
        '"notes": "short 1-sentence summary"}'
    ),
    "license_document": (
        "You are performing OCR on an Indian Driving Licence (DL). "
        "Return ONLY valid JSON with these keys:\n"
        '{"is_valid_dl": true/false, '
        '"dl_number": "string or null", '
        '"dl_expiry": "YYYY-MM-DD or null", '
        '"has_transport_class": true/false/null, '
        '"notes": "short 1-sentence summary"}'
    ),
}


def _parse_iso_date(date_val):
    if not date_val or not isinstance(date_val, str):
        return None
    for fmt in ("%Y-%m-%d", "%d-%m-%Y", "%d/%m/%Y"):
        try:
            return datetime.datetime.strptime(date_val.strip(), fmt).date()
        except ValueError:
            continue
    return None


def _build_checks_and_score(driver, doc_results):
    """Cross-check AI vision findings with driver-submitted fields and dates."""
    checks = []
    score = 100
    today = timezone.localdate()

    claimed_plate = _normalize_plate(driver.vehicle_number)
    claimed_cat = (driver.vehicle_category or "").lower()

    # 1. Vehicle Front Photo & Yellow Commercial Plate Check
    front = doc_results.get("vehicle_front_photo", {})
    if front.get("status") == "analyzed" and front.get("data"):
        fd = front["data"]
        if not fd.get("is_valid_vehicle_photo") or fd.get("is_screenshot_or_fake"):
            score -= 35
            checks.append({
                "label": "Vehicle Exterior Photo",
                "status": "fail",
                "detail": fd.get("notes") or "Photo does not clearly show a valid vehicle or appears to be a screenshot.",
            })
        else:
            checks.append({
                "label": "Vehicle Exterior Photo",
                "status": "pass",
                "detail": f"Detected {fd.get('detected_model_guess') or fd.get('detected_category')}. {fd.get('notes', '')}".strip(),
            })

        plate_color = fd.get("plate_color")
        if plate_color == "yellow_commercial":
            checks.append({
                "label": "Commercial Yellow Plate",
                "status": "pass",
                "detail": f"Yellow commercial taxi plate detected ({fd.get('plate_text') or 'text unreadable'}).",
            })
        elif plate_color == "white_private":
            score -= 35
            checks.append({
                "label": "Commercial Yellow Plate",
                "status": "fail",
                "detail": "White private number plate detected! Commercial yellow board is required for cab operations.",
            })
        else:
            score -= 10
            checks.append({
                "label": "Commercial Yellow Plate",
                "status": "warning",
                "detail": "Number plate color/text was not clearly visible in front photo.",
            })

        detected_plate = _normalize_plate(fd.get("plate_text"))
        if claimed_plate and detected_plate:
            if claimed_plate == detected_plate:
                checks.append({
                    "label": "Front Plate vs. Claimed Reg No",
                    "status": "pass",
                    "detail": f"Matches {driver.vehicle_number}.",
                })
            else:
                score -= 20
                checks.append({
                    "label": "Front Plate vs. Claimed Reg No",
                    "status": "warning",
                    "detail": f"Photo shows '{fd.get('plate_text')}' vs. entered '{driver.vehicle_number}'.",
                })

        det_cat = (fd.get("detected_category") or "").lower()
        if det_cat and claimed_cat and det_cat != "other":
            innova_family = {"innova", "crysta"}
            matched = (det_cat == claimed_cat) or (det_cat in innova_family and claimed_cat in innova_family)
            if matched:
                checks.append({
                    "label": "Vehicle Category Match",
                    "status": "pass",
                    "detail": f"Matches claimed category ({claimed_cat.upper()}).",
                })
            else:
                score -= 20
                checks.append({
                    "label": "Vehicle Category Match",
                    "status": "warning",
                    "detail": f"Photo looks like '{det_cat.upper()}', driver selected '{claimed_cat.upper()}'.",
                })
    else:
        score -= 10
        checks.append({
            "label": "Vehicle Exterior Photo",
            "status": "warning",
            "detail": front.get("reason") or "Vehicle front photo not uploaded for AI scan.",
        })

    # 2. Interior Photo Check
    interior = doc_results.get("vehicle_interior_photo", {})
    if interior.get("status") == "analyzed" and interior.get("data"):
        ind = interior["data"]
        if ind.get("cleanliness_ok"):
            checks.append({
                "label": "Cabin & Interior Condition",
                "status": "pass",
                "detail": ind.get("notes") or "Interior appears clean and suitable for passengers.",
            })
        else:
            score -= 15
            checks.append({
                "label": "Cabin & Interior Condition",
                "status": "warning",
                "detail": ind.get("notes") or "Cabin cleanliness/photo quality needs manual check.",
            })

    # 3. RC Document Check
    rc = doc_results.get("rc_document", {})
    if rc.get("status") == "analyzed" and rc.get("data"):
        rcd = rc["data"]
        rc_plate = _normalize_plate(rcd.get("registration_number"))
        if not rcd.get("is_valid_rc"):
            score -= 25
            checks.append({
                "label": "RC Certificate OCR",
                "status": "fail",
                "detail": rcd.get("notes") or "Uploaded image does not appear to be a valid RC document.",
            })
        else:
            plate_msg = f"Reg: {rcd.get('registration_number') or 'N/A'}"
            if claimed_plate and rc_plate and claimed_plate != rc_plate:
                score -= 20
                checks.append({
                    "label": "RC Registration Match",
                    "status": "warning",
                    "detail": f"RC shows '{rcd.get('registration_number')}' vs. entered '{driver.vehicle_number}'.",
                })
            else:
                checks.append({
                    "label": "RC Registration Check",
                    "status": "pass",
                    "detail": f"{plate_msg} • Class: {rcd.get('vehicle_class') or 'Checked'}",
                })

            if rcd.get("is_commercial_transport") is False:
                score -= 25
                checks.append({
                    "label": "RC Commercial Class",
                    "status": "fail",
                    "detail": f"RC vehicle class '{rcd.get('vehicle_class')}' appears non-commercial.",
                })

    # 4. Insurance & Fitness Expiry Checks (from AI OCR + typed dates)
    ins = doc_results.get("insurance_document", {})
    ins_expiry = driver.insurance_expiry
    if ins.get("status") == "analyzed" and ins.get("data"):
        insd = ins["data"]
        ai_ins_exp = _parse_iso_date(insd.get("policy_expiry"))
        if ai_ins_exp:
            ins_expiry = ai_ins_exp
        if not insd.get("is_valid_insurance"):
            score -= 20
            checks.append({
                "label": "Insurance Certificate OCR",
                "status": "warning",
                "detail": insd.get("notes") or "Could not verify insurance document clearly.",
            })

    if ins_expiry:
        days_left = (ins_expiry - today).days
        if days_left < 0:
            score -= 30
            checks.append({
                "label": "Insurance Validity",
                "status": "fail",
                "detail": f"Expired on {ins_expiry} ({abs(days_left)} days ago).",
            })
        elif days_left <= 30:
            score -= 5
            checks.append({
                "label": "Insurance Validity",
                "status": "warning",
                "detail": f"Expires soon on {ins_expiry} ({days_left} days left).",
            })
        else:
            checks.append({
                "label": "Insurance Validity",
                "status": "pass",
                "detail": f"Valid until {ins_expiry}.",
            })

    # 5. Driving Licence Check
    dl = doc_results.get("license_document", {})
    dl_expiry = driver.license_expiry
    if dl.get("status") == "analyzed" and dl.get("data"):
        dld = dl["data"]
        ai_dl_exp = _parse_iso_date(dld.get("dl_expiry"))
        if ai_dl_exp:
            dl_expiry = ai_dl_exp
        if not dld.get("is_valid_dl"):
            score -= 20
            checks.append({
                "label": "Driving Licence OCR",
                "status": "warning",
                "detail": dld.get("notes") or "Could not verify Driving Licence clearly.",
            })
        else:
            checks.append({
                "label": "Driving Licence OCR",
                "status": "pass",
                "detail": f"DL: {dld.get('dl_number') or driver.license_number or 'Detected'} • {dld.get('notes', '')}".strip(),
            })

    if dl_expiry:
        dl_days = (dl_expiry - today).days
        if dl_days < 0:
            score -= 30
            checks.append({
                "label": "Driving Licence Validity",
                "status": "fail",
                "detail": f"Expired on {dl_expiry}.",
            })
        else:
            checks.append({
                "label": "Driving Licence Validity",
                "status": "pass",
                "detail": f"Valid until {dl_expiry}.",
            })

    score = max(0, min(100, score))
    has_failure = any(c["status"] == "fail" for c in checks)
    has_warning = any(c["status"] == "warning" for c in checks)
    analyzed_count = sum(1 for v in doc_results.values() if v.get("status") == "analyzed")

    if analyzed_count == 0:
        overall_status = "flagged"
        summary = "No image files were analyzed by AI Vision (none uploaded yet). Manual review required."
    elif has_failure or score < 70:
        overall_status = "flagged"
        summary = "AI flagged potential compliance or vehicle mismatch issues. Review details before approving."
    elif has_warning or score < 85:
        overall_status = "flagged"
        summary = "AI pre-screen mostly looks good with minor warnings to double-check."
    else:
        overall_status = "verified"
        summary = "All uploaded vehicle photos and KYC documents passed NVIDIA AI pre-screening checks."

    return {
        "score": score,
        "overall_status": overall_status,
        "summary": summary,
        "checks": checks,
        "analyzed_count": analyzed_count,
    }


def verify_driver_vehicle_with_nvidia(driver):
    """
    Runs NVIDIA NIM Vision inspection across all uploaded base64 photos/docs for a Driver.
    Saves structured results directly onto `driver` and returns the report dict.
    """
    api_key, model, endpoint = get_nvidia_config()
    if not api_key:
        report = {
            "error": "NVIDIA API Key is not configured yet. Add it in Admin Dashboard -> AI Settings.",
            "summary": "Configure your free NVIDIA API key (from build.nvidia.com) inside Admin AI Settings to run automated vehicle checks.",
            "checks": [],
            "documents": {},
        }
        driver.ai_verification_status = "error"
        driver.ai_verification_report = report
        driver.ai_verified_at = timezone.now()
        driver.save(update_fields=["ai_verification_status", "ai_verification_report", "ai_verified_at"])
        return {"success": False, "status": "error", "report": report}

    doc_results = {}
    api_errors = []

    for field_name, prompt in DOCUMENT_PROMPTS.items():
        raw_base64 = getattr(driver, field_name, None)
        data_url, skip_reason = _validate_base64_data_url(raw_base64)
        if skip_reason:
            reason_map = {
                "not_uploaded": "Not uploaded by driver yet.",
                "file_too_large": "Image exceeds 1.8 MB optimized limit.",
                "pdf_uploaded": "PDF uploaded (upload JPG/PNG photo for AI inspection).",
                "invalid_image_format": "Unsupported image encoding.",
            }
            doc_results[field_name] = {"status": "skipped", "reason": reason_map.get(skip_reason, skip_reason)}
            continue

        res = _call_nvidia_vision(api_key, model, endpoint, data_url, prompt)
        if not res["ok"]:
            api_errors.append(f"{field_name}: {res['error']}")
            doc_results[field_name] = {"status": "error", "reason": res["error"]}
        elif res["parsed"] is not None:
            doc_results[field_name] = {"status": "analyzed", "data": res["parsed"]}
        else:
            doc_results[field_name] = {"status": "analyzed", "data": {"notes": res.get("raw", "")[:250]}}

    evaluation = _build_checks_and_score(driver, doc_results)

    if api_errors and evaluation["analyzed_count"] == 0:
        final_status = "error"
        evaluation["summary"] = f"NVIDIA API request failed: {api_errors[0]}"
    else:
        final_status = evaluation["overall_status"]

    report = {
        "model": model,
        "analyzedAt": timezone.now().isoformat(),
        "score": evaluation["score"],
        "overallStatus": final_status,
        "summary": evaluation["summary"],
        "checks": evaluation["checks"],
        "documents": doc_results,
        "errors": api_errors,
    }

    driver.ai_verification_status = final_status
    driver.ai_verification_score = evaluation["score"]
    driver.ai_verification_report = report
    driver.ai_verified_at = timezone.now()
    driver.save(update_fields=[
        "ai_verification_status",
        "ai_verification_score",
        "ai_verification_report",
        "ai_verified_at",
    ])

    return {
        "success": True,
        "status": final_status,
        "score": evaluation["score"],
        "report": report,
    }


def run_ai_verification_async(driver_id):
    """Trigger NVIDIA AI verification in background if NVIDIA API key is configured."""
    api_key, _, _ = get_nvidia_config()
    if not api_key:
        return False

    def _worker():
        from .models import Driver
        close_old_connections()
        try:
            drv = Driver.objects.filter(pk=driver_id).first()
            if drv:
                verify_driver_vehicle_with_nvidia(drv)
        except Exception:
            pass
        finally:
            close_old_connections()

    threading.Thread(target=_worker, daemon=True).start()
    return True
