import React, { useState, useEffect } from "react";
import { useNavigate } from "react-router-dom";
import { Sparkles, Check, Info, ArrowRight, RefreshCw } from "lucide-react";
import { getPricingMatrix } from "../api";

export default function Pricing() {
  const navigate = useNavigate();
  const [pricingMatrix, setPricingMatrix] = useState(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(false);

  const loadPricing = async () => {
    setLoading(true);
    setError(false);
    const matrix = await getPricingMatrix();
    if (matrix && Object.keys(matrix).length > 0) {
      setPricingMatrix(matrix);
    } else {
      setPricingMatrix(null);
      setError(true);
    }
    setLoading(false);
  };

  useEffect(() => {
    loadPricing();
  }, []);

  const featuresByCode = {
    sedan: ["AC Vehicle", "Professional Driver", "GPS Tracking", "24/7 Support", "Comfortable Seating"],
    muv: ["Spacious Interior", "AC Vehicle", "Luggage Space", "Professional Driver", "GPS Tracking", "24/7 Support"],
    innova: ["INNOVA 6+1 AC", "Professional Driver", "GPS Navigation", "24/7 Support", "Extra Legroom", "Large Boot Space", "Premium Comfort"],
    crysta: ["INNOVA CRYSTA 6+1 AC", "Professional Driver", "Advanced GPS Navigation", "Premium Sound System", "Multiple USB Ports", "Extra Large Boot Space", "Luxury Comfort Seating", "Leather Upholstery", "Climate Control"],
  };

  const pricingData = pricingMatrix
    ? Object.entries(pricingMatrix).map(([code, config]) => ({
        name: (config.name || code).toUpperCase(),
        description: code === "sedan" ? "Perfect for up to 4 passengers" : code === "crysta" ? "Luxury 6+1 AC Vehicle" : "Comfortable AC Outstation Cab",
        oneWay: {
          rate: String(Number(config.oneway_rate)),
          minDistance: `${config.min_oneway_km} KM`,
          allowance: String(Number(config.driver_allowance)),
        },
        roundTrip: {
          rate: String(Number(config.roundtrip_rate)),
          minDistance: `${config.min_roundtrip_km} KM`,
          allowance: String(Number(config.driver_allowance)),
        },
        features: featuresByCode[code] || ["AC Vehicle", "Professional Driver", "GPS Tracking", "24/7 Support"],
        popular: code === "innova",
      }))
    : [];

  const firstVehicle = pricingMatrix ? Object.values(pricingMatrix)[0] : null;
  const policyTerms = [
    { title: "Additional Charges", description: "Toll, state permit, parking fees and hill station surcharges are extra and to be paid directly by the customer." },
    {
      title: "Long Distance Allowance",
      description: firstVehicle
        ? `For single-day travel exceeding 400 km, a driver allowance of ₹${Number(firstVehicle.over_400km_allowance)}/- applies.`
        : "Long-distance driver allowance applies as per live tariff rules.",
    },
  ];

  const scrollToBooking = () => {
    navigate("/");
  };

  // State to manage One-Way vs. Round-Trip tab selection locally per vehicle
  return (
    <section id="pricing" className="py-16 md:py-24 bg-muted/30">
      <div className="container mx-auto px-4">
        {/* Section Header */}
        <div className="text-center mb-12 md:mb-16">
          <h2 className="text-3xl md:text-4xl font-extrabold text-foreground mb-4">
            Transparent Pricing
          </h2>
          <p className="text-base md:text-lg text-muted-foreground max-w-2xl mx-auto leading-relaxed">
            No hidden charges, zero surprises. Choose the perfect vehicle for your destination with our competitive and honest pricing structures.
          </p>
        </div>

        {/* Pricing Cards Grid */}
        {loading ? (
          <div className="max-w-4xl mx-auto py-12 text-center text-sm font-bold text-muted-foreground">
            Loading live tariff matrix from database...
          </div>
        ) : error || pricingData.length === 0 ? (
          <div className="max-w-xl mx-auto mb-12 p-6 rounded-2xl bg-destructive/10 border border-destructive/20 text-center space-y-3">
            <p className="text-sm font-black text-destructive">
              Unable to load live cab rates from server. Please retry or contact Admin.
            </p>
            <button
              type="button"
              onClick={loadPricing}
              className="px-4 py-2 rounded-xl bg-primary text-primary-foreground text-xs font-black inline-flex items-center gap-1.5"
            >
              <RefreshCw className="w-3.5 h-3.5" />
              <span>Retry Live Pricing</span>
            </button>
          </div>
        ) : (
          <div className="grid md:grid-cols-2 gap-8 max-w-6xl mx-auto mb-16">
            {pricingData.map((vehicle, index) => (
              <PricingCard 
                key={index} 
                vehicle={vehicle} 
                onBookClick={scrollToBooking} 
              />
            ))}
          </div>
        )}

        {/* Bottom Terms & Policies */}
        <div className="max-w-4xl mx-auto bg-card rounded-2xl border border-border p-6 md:p-8 shadow-card flex flex-col md:flex-row gap-6 md:gap-8 items-start">
          <div className="w-12 h-12 bg-primary/10 rounded-xl flex items-center justify-center shrink-0">
            <Info className="w-6 h-6 text-primary" />
          </div>
          <div className="space-y-4">
            <h3 className="text-lg font-bold text-foreground">Terms & Journey Guidelines</h3>
            <div className="grid sm:grid-cols-2 gap-6">
              {policyTerms.map((term, idx) => (
                <div key={idx} className="space-y-1.5">
                  <h4 className="text-sm font-black text-foreground">{term.title}</h4>
                  <p className="text-xs md:text-sm text-muted-foreground leading-relaxed">
                    {term.description}
                  </p>
                </div>
              ))}
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}

// Inner Component for isolated state control on each card
function PricingCard({ vehicle, onBookClick }) {
  const [tripTab, setTripTab] = useState("oneway"); // 'oneway' or 'round'

  const activePlan = tripTab === "oneway" ? vehicle.oneWay : vehicle.roundTrip;

  return (
    <div
      className={`bg-card rounded-3xl border p-6 md:p-8 card-3d relative overflow-hidden flex flex-col justify-between ${
        vehicle.popular ? "shadow-premium border-primary/50 ring-2 ring-primary/10" : "border-border shadow-card"
      }`}
    >
      {/* Most Popular Ribbon */}
      {vehicle.popular && (
        <div className="absolute top-4 right-4 bg-accent text-accent-foreground text-[10px] font-black uppercase tracking-widest px-3 py-1 rounded-full flex items-center gap-1 border border-accent/20">
          <Sparkles className="w-3 h-3 fill-accent-foreground" />
          <span>Most Popular</span>
        </div>
      )}

      {/* Header */}
      <div>
        <h3 className="text-2xl font-black text-foreground uppercase tracking-tight mb-1">
          {vehicle.name}
        </h3>
        <p className="text-sm text-muted-foreground mb-6 font-semibold">
          {vehicle.description}
        </p>

        {/* Tab Selection */}
        <div className="grid grid-cols-2 bg-muted p-1 rounded-xl mb-6">
          <button
            type="button"
            onClick={() => setTripTab("oneway")}
            className={`py-2 rounded-lg text-xs font-bold transition-all focus:outline-none ${
              tripTab === "oneway"
                ? "bg-background text-primary shadow-sm"
                : "text-muted-foreground hover:text-foreground"
            }`}
          >
            One-Way Trip
          </button>
          <button
            type="button"
            onClick={() => setTripTab("round")}
            className={`py-2 rounded-lg text-xs font-bold transition-all focus:outline-none ${
              tripTab === "round"
                ? "bg-background text-primary shadow-sm"
                : "text-muted-foreground hover:text-foreground"
            }`}
          >
            Round Trip
          </button>
        </div>

        {/* Pricing Info */}
        <div className="space-y-4 py-4 border-t border-b border-border/80 mb-6 bg-muted/20 rounded-2xl p-4">
          <div className="flex justify-between items-baseline">
            <span className="text-xs font-bold text-muted-foreground uppercase tracking-wider">Per-KM Rate:</span>
            <span className="text-2xl font-black text-primary">₹{activePlan.rate} <span className="text-xs font-semibold text-muted-foreground">/ km</span></span>
          </div>
          <div className="flex justify-between items-center text-xs font-semibold">
            <span className="text-muted-foreground uppercase tracking-wider">Min Distance Charge:</span>
            <span className="text-foreground">{activePlan.minDistance}</span>
          </div>
          <div className="flex justify-between items-center text-xs font-semibold">
            <span className="text-muted-foreground uppercase tracking-wider">Driver Allowance:</span>
            <span className="text-foreground">₹{activePlan.allowance} / day</span>
          </div>
        </div>

        {/* Features Checklist */}
        <ul className="space-y-2.5 mb-8">
          {vehicle.features.map((feat, fIdx) => (
            <li key={fIdx} className="flex items-center gap-2 text-xs md:text-sm text-muted-foreground font-semibold">
              <Check className="w-4 h-4 text-primary shrink-0" />
              <span>{feat}</span>
            </li>
          ))}
        </ul>
      </div>

      {/* Button Action */}
      <button
        onClick={onBookClick}
        className={`w-full py-3.5 rounded-2xl font-bold flex items-center justify-center gap-2 text-sm btn-3d shadow-md hover:shadow-lg transition-all ${
          vehicle.popular
            ? "bg-primary text-primary-foreground hover:bg-primary/95"
            : "bg-secondary text-foreground hover:bg-secondary/80 border border-border"
        }`}
      >
        <span>Book {vehicle.name} Now</span>
        <ArrowRight className="w-4 h-4" />
      </button>
    </div>
  );
}
