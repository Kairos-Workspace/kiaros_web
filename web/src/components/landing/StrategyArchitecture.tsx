"use client";

import { T } from "@/components/i18n/T";
import { useTranslation } from "@/components/i18n/LanguageProvider";
import Link from "next/link";
import { useCallback, useEffect, useState, useRef } from "react";

interface StrategyItem {
  id: string;
  number: string;
  title: string;
  shortName: string;
  badge: string;
  description: string;
  features: string[];
  timeframe: string;
}

const STRATEGIES: StrategyItem[] = [
  {
    id: "flow",
    number: "01",
    title: "Orderflow Intelligence",
    shortName: "Flow",
    badge: "LIVE EXECUTION",
    description:
      "Algorithmic Intelligence monitors live Gold microstructure and publishes precise entries when confluence locks — without revealing proprietary model layers.",
    features: [
      "Multi-session Gold coverage",
      "Entry · Stop · TP ladder in one ticket",
      "Audited win / loss track record",
      "Instant Telegram + terminal dispatch",
    ],
    timeframe: "Multi-horizon",
  },
  {
    id: "risk",
    number: "02",
    title: "Risk Architecture",
    shortName: "Risk",
    badge: "CAPITAL PROTECTION",
    description:
      "Every setup ships with a defined invalidation and staged take-profits so followers manage risk the same way the engine scores outcomes.",
    features: [
      "Hard stop on every signal",
      "TP1 / TP2 / TP3 profit ladder",
      "Breakeven guidance after TP1",
      "Transparent closed-trade audit",
    ],
    timeframe: "Per setup",
  },
  {
    id: "speed",
    number: "03",
    title: "Realtime Delivery",
    shortName: "Live",
    badge: "ZERO DELAY STACK",
    description:
      "Signals land on the dashboard and Telegram as soon as Algorithmic Intelligence confirms — chart context included when available.",
    features: [
      "Web + Telegram dual feed",
      "Chart screenshot when available",
      "Outcome alerts on TP / SL",
      "No monthly signal paywall",
    ],
    timeframe: "Always on",
  },
];

const AUTO_SLIDE_INTERVAL = 3800; // 3.8 seconds

export function StrategyArchitecture() {
  const { t } = useTranslation();
  const [itemsPerPage, setItemsPerPage] = useState<number>(3);
  const [currentIndex, setCurrentIndex] = useState<number>(0);
  const [isPaused, setIsPaused] = useState<boolean>(false);
  const touchStartXRef = useRef<number | null>(null);
  const touchEndXRef = useRef<number | null>(null);

  // Responsive items-per-page calculation
  useEffect(() => {
    function handleResize() {
      if (window.innerWidth < 640) {
        setItemsPerPage(1);
      } else if (window.innerWidth < 1024) {
        setItemsPerPage(2);
      } else {
        setItemsPerPage(3);
      }
    }

    handleResize();
    window.addEventListener("resize", handleResize);
    return () => window.removeEventListener("resize", handleResize);
  }, []);

  const maxIndex = Math.max(0, STRATEGIES.length - itemsPerPage);
  const safeIndex = Math.min(currentIndex, maxIndex);

  const handlePrev = useCallback(() => {
    setCurrentIndex((prev) => {
      const clamped = Math.min(prev, maxIndex);
      return clamped <= 0 ? maxIndex : clamped - 1;
    });
  }, [maxIndex]);

  const handleNext = useCallback(() => {
    setCurrentIndex((prev) => {
      const clamped = Math.min(prev, maxIndex);
      return clamped >= maxIndex ? 0 : clamped + 1;
    });
  }, [maxIndex]);

  // Automatic slide interval (pauses on user hover or touch)
  useEffect(() => {
    if (isPaused || maxIndex <= 0) return;

    const timer = setInterval(() => {
      handleNext();
    }, AUTO_SLIDE_INTERVAL);

    return () => clearInterval(timer);
  }, [isPaused, maxIndex, handleNext]);

  // Touch swipe support for mobile
  const handleTouchStart = (e: React.TouchEvent) => {
    setIsPaused(true);
    touchStartXRef.current = e.touches[0].clientX;
    touchEndXRef.current = null;
  };

  const handleTouchMove = (e: React.TouchEvent) => {
    touchEndXRef.current = e.touches[0].clientX;
  };

  const handleTouchEnd = () => {
    if (touchStartXRef.current !== null && touchEndXRef.current !== null) {
      const diff = touchStartXRef.current - touchEndXRef.current;
      const threshold = 40; // min swipe distance in px

      if (diff > threshold) {
        handleNext();
      } else if (diff < -threshold) {
        handlePrev();
      }
    }

    touchStartXRef.current = null;
    touchEndXRef.current = null;
    setIsPaused(false);
  };

  return (
    <section id="architecture" className="relative border-b border-zinc-200/80 bg-white py-16 md:py-24">
      <div className="page-container relative z-10">
        {/* Section Header */}
        <div className="mx-auto max-w-3xl text-center">
          <h2 className="text-3xl font-black tracking-tight text-zinc-950 sm:text-4xl md:text-5xl">
            <T>{"Algorithmic Intelligence"}</T> </h2>
          <p className="mt-3 text-sm text-zinc-600 sm:text-base leading-relaxed">
            <T>{"Proprietary quantitative models scan Gold in real time and publish precise entries, stops, and targets — methodology stays private; execution stays transparent."}</T> </p>
        </div>

        {/* Carousel: Multi-Card Slider with Elevated Center Focal Card */}
        <div
          className="relative mt-10 px-2 sm:px-6"
          onMouseEnter={() => setIsPaused(true)}
          onMouseLeave={() => setIsPaused(false)}
        >
          {/* Left Arrow Button */}
          <button
            type="button"
            onClick={handlePrev}
            aria-label={t("Previous strategy")}
            className="absolute -left-2 sm:-left-5 top-1/2 z-30 flex h-10 w-10 sm:h-12 sm:w-12 -translate-y-1/2 items-center justify-center rounded-full bg-zinc-950 text-white shadow-xl transition-all hover:bg-zinc-800 hover:scale-105 active:scale-95"
          >
            <svg
              className="h-5 w-5 sm:h-6 sm:w-6"
              fill="none"
              viewBox="0 0 24 24"
              stroke="currentColor"
              strokeWidth={2.5}
            >
              <path strokeLinecap="round" strokeLinejoin="round" d="M15 19l-7-7 7-7" />
            </svg>
          </button>

          {/* Right Arrow Button */}
          <button
            type="button"
            onClick={handleNext}
            aria-label={t("Next strategy")}
            className="absolute -right-2 sm:-right-5 top-1/2 z-30 flex h-10 w-10 sm:h-12 sm:w-12 -translate-y-1/2 items-center justify-center rounded-full bg-zinc-950 text-white shadow-xl transition-all hover:bg-zinc-800 hover:scale-105 active:scale-95"
          >
            <svg
              className="h-5 w-5 sm:h-6 sm:w-6"
              fill="none"
              viewBox="0 0 24 24"
              stroke="currentColor"
              strokeWidth={2.5}
            >
              <path strokeLinecap="round" strokeLinejoin="round" d="M9 5l7 7-7 7" />
            </svg>
          </button>

          {/* Slider Overflow Mask (with generous vertical padding for popped card) */}
          <div
            className="overflow-hidden py-8 sm:py-12"
            onTouchStart={handleTouchStart}
            onTouchMove={handleTouchMove}
            onTouchEnd={handleTouchEnd}
          >
            {/* Sliding Track */}
            <div
              className="flex items-center transition-transform duration-500 ease-out will-change-transform"
              style={{
                transform: `translateX(-${safeIndex * (100 / itemsPerPage)}%)`,
              }}
            >
              {STRATEGIES.map((s, idx) => {
                // Determine whether this card is the middle/focal card
                const isMiddle =
                  itemsPerPage === 3
                    ? idx === safeIndex + 1
                    : itemsPerPage === 1
                      ? idx === safeIndex
                      : idx === safeIndex;

                return (
                  <div
                    key={s.id}
                    className={`shrink-0 px-2.5 sm:px-3.5 transition-all duration-500 ease-out ${
                      isMiddle
                        ? "z-20 relative"
                        : "z-10 relative opacity-85 sm:opacity-90 hover:opacity-100"
                    }`}
                    style={{ width: `${100 / itemsPerPage}%` }}
                  >
                    <div
                      className={`group relative flex h-full flex-col justify-between rounded-2xl border bg-white p-6 sm:p-7 transition-all duration-500 ease-out ${
                        isMiddle
                          ? "-translate-y-3 sm:-translate-y-4 scale-[1.03] sm:scale-[1.05] border-zinc-900/90 shadow-[0_25px_50px_-12px_rgba(0,0,0,0.22)] ring-1 ring-zinc-900/10"
                          : "scale-[0.97] border-zinc-200 shadow-sm hover:border-zinc-400 hover:shadow-md"
                      }`}
                    >
                      <div>
                        {/* Top Badge & Number */}
                        <div className="flex items-center justify-between gap-2">
                          <span
                            className={`rounded-md border px-2.5 py-0.5 font-mono text-[10px] font-bold uppercase tracking-wider transition-colors duration-300 ${
                              isMiddle
                                ? "border-zinc-900 bg-zinc-950 text-white"
                                : "border-zinc-200 bg-zinc-100 text-zinc-900"
                            }`}
                          >
                            <T>{s.badge}</T>
                          </span>
                          <span
                            className={`font-mono text-xs font-bold transition-colors duration-300 ${
                              isMiddle ? "text-zinc-950" : "text-zinc-400"
                            }`}
                          >
                            {s.number}
                          </span>
                        </div>

                        {/* Strategy Title */}
                        <h3 className="mt-4 text-lg font-bold tracking-tight text-zinc-950 transition-colors group-hover:text-black">
                          <T>{s.title}</T>
                        </h3>

                        {/* Description */}
                        <p className="mt-2 text-xs leading-relaxed text-zinc-600">
                          <T>{s.description}</T>
                        </p>

                        {/* Execution Details */}
                        <div className="mt-5 border-t border-zinc-100 pt-4">
                          <div className="mb-3 flex items-center justify-between font-mono text-[11px] text-zinc-500">
                            <span className="font-semibold uppercase tracking-wider"><T>{"HORIZON"}</T></span>
                            <span className="font-bold text-zinc-900"><T>{s.timeframe}</T></span>
                          </div>

                          <p className="font-mono text-[10px] font-bold uppercase tracking-wider text-zinc-500">
                            <T>{"Execution Mechanics"}</T> </p>
                          <ul className="mt-2 space-y-2 text-xs text-zinc-700">
                            {s.features.map((f) => (
                              <li key={f} className="flex items-start gap-2">
                                <span className="shrink-0 font-bold text-zinc-950">✓</span>
                                <span><T>{f}</T></span>
                              </li>
                            ))}
                          </ul>
                        </div>
                      </div>

                      {/* Bottom CTA Link */}
                      <div className="mt-6 border-t border-zinc-100 pt-4">
                        <Link
                          href="/signals"
                          className={`inline-flex items-center gap-1.5 font-mono text-xs font-bold transition-colors ${
                            isMiddle
                              ? "text-zinc-950 hover:text-black font-extrabold"
                              : "text-zinc-700 hover:text-black"
                          }`}
                        >
                          <span>{t("Explore live signals")}</span>
                          <span className="transition-transform group-hover:translate-x-1">→</span>
                        </Link>
                      </div>
                    </div>
                  </div>
                );
              })}
            </div>
          </div>

          {/* Carousel Pagination Dots */}
          <div className="mt-4 flex items-center justify-center gap-2">
            {Array.from({ length: maxIndex + 1 }).map((_, idx) => (
              <button
                key={idx}
                type="button"
                onClick={() => setCurrentIndex(idx)}
                aria-label={t("Go to slide {number}", { number: idx + 1 })}
                className={`h-2 transition-all duration-300 rounded-full ${
                  safeIndex === idx
                    ? "w-6 bg-zinc-950"
                    : "w-2 bg-zinc-300 hover:bg-zinc-400"
                }`}
              />
            ))}
          </div>
        </div>
      </div>
    </section>
  );
}
