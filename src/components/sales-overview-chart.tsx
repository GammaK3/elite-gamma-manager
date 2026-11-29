"use client";

import { useMemo, useState } from "react";
import {
  aggregateSalesByDay,
  getSalesPeriodRange,
  isIncludedSale,
  totalRegisteredSales,
  type RegisteredSale,
  type SalesPeriod,
} from "@/lib/sales-overview";

type SalesOverviewChartProps = {
  sales: RegisteredSale[];
  period: SalesPeriod;
  onPeriodChange: (period: SalesPeriod) => void;
  loading: boolean;
  darkMode: boolean;
  now: Date | null;
  error: string;
};

const periodOptions: Array<{ value: SalesPeriod; label: string }> = [
  { value: "month", label: "Este mes" },
  { value: "7d", label: "7 días" },
  { value: "30d", label: "30 días" },
  { value: "90d", label: "90 días" },
  { value: "year", label: "Este año" },
];

function formatPen(amount: number) {
  return new Intl.NumberFormat("es-PE", {
    style: "currency",
    currency: "PEN",
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  }).format(Number.isFinite(amount) ? amount : 0);
}

function formatAxisAmount(amount: number) {
  if (amount >= 1_000_000) return `S/ ${(amount / 1_000_000).toFixed(1)} M`;
  if (amount >= 10_000) return `S/ ${(amount / 1_000).toFixed(0)} mil`;
  if (amount >= 1_000) return `S/ ${(amount / 1_000).toFixed(1)} mil`;
  return `S/ ${new Intl.NumberFormat("es-PE", { maximumFractionDigits: 2 }).format(amount)}`;
}

export default function SalesOverviewChart({
  sales,
  period,
  onPeriodChange,
  loading,
  darkMode,
  now,
  error,
}: SalesOverviewChartProps) {
  const [activePoint, setActivePoint] = useState<number | null>(null);
  const range = useMemo(() => getSalesPeriodRange(period, now ?? new Date(0)), [period, now]);
  const points = useMemo(() => aggregateSalesByDay(sales, range), [range, sales]);
  const eligibleSales = sales.filter((sale) => isIncludedSale(sale, range));
  const total = totalRegisteredSales(eligibleSales);
  const saleCount = eligibleSales.length;
  const maxValue = Math.max(...points.map((point) => point.amount), 0);
  const yStepMagnitude = maxValue === 0 ? 1 : 10 ** Math.floor(Math.log10(maxValue / 3));
  const yMax = maxValue === 0 ? 1 : Math.ceil(maxValue / (3 * yStepMagnitude)) * yStepMagnitude * 3;
  const chart = { width: 900, height: 270, left: 76, right: 18, top: 18, bottom: 38 };
  const plotWidth = chart.width - chart.left - chart.right;
  const plotHeight = chart.height - chart.top - chart.bottom;
  const coordinates = points.map((point, index) => ({
    x: chart.left + (points.length <= 1 ? 0 : (index / (points.length - 1)) * plotWidth),
    y: chart.top + plotHeight - (point.amount / yMax) * plotHeight,
  }));
  const linePath = coordinates.map(({ x, y }, index) => `${index === 0 ? "M" : "L"} ${x} ${y}`).join(" ");
  const areaPath = coordinates.length
    ? `${linePath} L ${coordinates[coordinates.length - 1].x} ${chart.top + plotHeight} L ${coordinates[0].x} ${chart.top + plotHeight} Z`
    : "";
  const active = activePoint === null ? null : points[activePoint];
  const activeCoordinate = activePoint === null ? null : coordinates[activePoint];
  const gridColor = darkMode ? "#344052" : "#E7EAF0";
  const axisColor = darkMode ? "#98A4B5" : "#727B8A";
  const cardClass = darkMode ? "border-[#293241] bg-[#171D28]" : "border-[#EAECF0] bg-white";
  const mutedClass = darkMode ? "text-[#A0ABBC]" : "text-[#78808E]";
  const dateFormatter = new Intl.DateTimeFormat("es-PE", { day: "2-digit", month: "short" });
  const activeDateFormatter = new Intl.DateTimeFormat("es-PE", {
    weekday: "long",
    day: "numeric",
    month: "long",
    year: "numeric",
  });
  const xTickIndexes = Array.from(new Set([0, Math.floor((points.length - 1) / 3), Math.floor(((points.length - 1) * 2) / 3), points.length - 1]));

  return (
    <section className={`mt-5 min-w-0 overflow-hidden rounded-2xl border p-4 shadow-sm sm:p-6 ${cardClass}`} aria-labelledby="sales-overview-title">
      <div className="flex flex-col gap-4 sm:flex-row sm:items-start sm:justify-between">
        <div>
          <h3 id="sales-overview-title" className="text-base font-bold sm:text-lg">Resumen de ventas</h3>
          <p className={`mt-1 text-xs sm:text-sm ${mutedClass}`}>Evolución de ventas registradas</p>
          <div className="mt-4 flex flex-wrap items-baseline gap-x-3 gap-y-1">
            <p className="text-2xl font-bold tracking-tight tabular-nums sm:text-3xl">{loading ? "Cargando…" : error ? "—" : formatPen(total)}</p>
            <p className={`text-xs ${mutedClass}`}>{loading ? "Actualizando ventas…" : error ? "Datos no disponibles" : `${saleCount} ${saleCount === 1 ? "venta registrada" : "ventas registradas"}`}</p>
          </div>
        </div>
        <div className="flex max-w-full gap-1 overflow-x-auto rounded-xl p-1 [scrollbar-width:none]" role="group" aria-label="Período de ventas">
          {periodOptions.map((option) => {
            const selected = period === option.value;
            return (
              <button
                key={option.value}
                type="button"
                disabled={loading}
                onClick={() => { setActivePoint(null); onPeriodChange(option.value); }}
                aria-pressed={selected}
                className={`shrink-0 rounded-lg px-3 py-2 text-xs font-semibold transition-colors focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#F39A38] ${selected ? "bg-[#F39A38] text-[#241A10] shadow-sm" : darkMode ? "text-[#B7C0CE] hover:bg-[#232C3A]" : "text-[#667085] hover:bg-[#F3F4F6]"}`}
              >
                {option.label}
              </button>
            );
          })}
        </div>
      </div>

      <div className="relative mt-5 min-w-0" aria-busy={loading}>
        <svg viewBox={`0 0 ${chart.width} ${chart.height}`} className="sales-chart-enter block h-auto max-h-[300px] w-full overflow-visible" role="group" aria-label={`Ventas registradas: ${formatPen(total)} en ${saleCount} ventas`}>
          <defs>
            <linearGradient id="sales-area-gradient" x1="0" x2="0" y1="0" y2="1">
              <stop offset="0%" stopColor="#F39A38" stopOpacity={darkMode ? "0.34" : "0.25"} />
              <stop offset="100%" stopColor="#F39A38" stopOpacity="0.015" />
            </linearGradient>
          </defs>
          {[0, 1, 2, 3].map((tick) => {
            const y = chart.top + (plotHeight / 3) * tick;
            const amount = yMax - (yMax / 3) * tick;
            return (
              <g key={tick}>
                <line x1={chart.left} x2={chart.width - chart.right} y1={y} y2={y} stroke={gridColor} strokeDasharray={tick === 3 ? undefined : "3 6"} />
                <text x={chart.left - 10} y={y + 4} textAnchor="end" fill={axisColor} fontSize="11">{formatAxisAmount(amount)}</text>
              </g>
            );
          })}
          {areaPath && saleCount > 0 && !error && !loading && <path d={areaPath} fill="url(#sales-area-gradient)" />}
          {linePath && saleCount > 0 && !error && !loading && <path d={linePath} fill="none" stroke="#F39A38" strokeLinecap="round" strokeLinejoin="round" strokeWidth="3" vectorEffect="non-scaling-stroke" />}
          {xTickIndexes.map((index) => {
            const coordinate = coordinates[index];
            const point = points[index];
            if (!coordinate || !point) return null;
            return (
              <text key={`${index}-${point.date.toISOString().slice(0, 10)}`} x={coordinate.x} y={chart.height - 8} textAnchor={index === 0 ? "start" : index === points.length - 1 ? "end" : "middle"} fill={axisColor} fontSize="11">
                {dateFormatter.format(point.date)}
              </text>
            );
          })}
          {coordinates.map((coordinate, index) => saleCount > 0 && !error && !loading ? (
            <g key={index}>
              <circle cx={coordinate.x} cy={coordinate.y} r="12" fill="transparent" tabIndex={0} role="button" aria-label={`${activeDateFormatter.format(points[index].date)}, ${formatPen(points[index].amount)}, ${points[index].count} ventas`} onPointerEnter={(event) => { if (event.pointerType === "mouse") setActivePoint(index); }} onPointerLeave={(event) => { if (event.pointerType === "mouse") setActivePoint(null); }} onFocus={() => setActivePoint(index)} onBlur={() => setActivePoint(null)} onClick={() => setActivePoint(activePoint === index ? null : index)} />
              {activePoint === index && <circle cx={coordinate.x} cy={coordinate.y} r="5" fill="#F39A38" stroke={darkMode ? "#171D28" : "white"} strokeWidth="2" pointerEvents="none" />}
            </g>
          ) : null)}
          {(saleCount === 0 || error || loading) && (
            <text x={chart.left + plotWidth / 2} y={chart.top + plotHeight / 2} textAnchor="middle" fill={axisColor} fontSize="13">
              {error ? "No se pudieron cargar las ventas" : loading ? "Cargando ventas…" : "Sin ventas registradas en este período"}
            </text>
          )}
        </svg>

        {active && activeCoordinate && (
          <div className={`pointer-events-none absolute z-10 min-w-44 -translate-x-1/2 -translate-y-full rounded-xl border px-3 py-2 shadow-xl ${darkMode ? "border-[#465266] bg-[#10151E] text-white" : "border-[#E1E5EB] bg-white text-[#20232B]"}`} style={{ left: `clamp(88px, ${(activeCoordinate.x / chart.width) * 100}%, calc(100% - 88px))`, top: `${(activeCoordinate.y / chart.height) * 100}%` }} role="status">
            <p className={`text-[10px] capitalize ${mutedClass}`}>{activeDateFormatter.format(active.date)}</p>
            <p className="mt-1 text-sm font-bold tabular-nums">{formatPen(active.amount)}</p>
            <p className={`mt-0.5 text-[10px] ${mutedClass}`}>{active.count} {active.count === 1 ? "venta" : "ventas"}</p>
          </div>
        )}
      </div>
      <p className={`mt-1 text-[10px] ${mutedClass}`}>Importe de ventas según fecha de venta · sin filtrar por cobros</p>
      <style jsx>{`
        @keyframes sales-chart-enter {
          from { opacity: 0; transform: translateY(6px); }
          to { opacity: 1; transform: translateY(0); }
        }
        .sales-chart-enter { animation: sales-chart-enter 480ms ease-out both; }
        @media (prefers-reduced-motion: reduce) {
          .sales-chart-enter { animation: none; }
        }
      `}</style>
    </section>
  );
}
