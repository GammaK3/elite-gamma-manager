export type SalesPeriod = "month" | "7d" | "30d" | "90d" | "year";

export type RegisteredSale = {
  sale_date: string;
  total_amount: number | string;
  status: string;
};

export type SalesRange = { start: Date; end: Date };

export type SalesDay = {
  date: Date;
  amount: number;
  count: number;
};

export function getSalesPeriodRange(period: SalesPeriod, now: Date): SalesRange {
  const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  const tomorrow = new Date(today);
  tomorrow.setDate(tomorrow.getDate() + 1);

  if (period === "month") {
    return {
      start: new Date(now.getFullYear(), now.getMonth(), 1),
      end: new Date(now.getFullYear(), now.getMonth() + 1, 1),
    };
  }
  if (period === "year") return { start: new Date(now.getFullYear(), 0, 1), end: tomorrow };

  const days = period === "7d" ? 7 : period === "30d" ? 30 : 90;
  const start = new Date(today);
  start.setDate(start.getDate() - days + 1);
  return { start, end: tomorrow };
}

export function getSalesQueryRange(period: SalesPeriod, now: Date): SalesRange {
  const monthRange = getSalesPeriodRange("month", now);
  const selectedRange = getSalesPeriodRange(period, now);
  return {
    start: new Date(Math.min(monthRange.start.getTime(), selectedRange.start.getTime())),
    end: new Date(Math.max(monthRange.end.getTime(), selectedRange.end.getTime())),
  };
}

export function isIncludedSale(sale: RegisteredSale, range: SalesRange): boolean {
  const saleDate = new Date(sale.sale_date);
  return !["draft", "cancelled"].includes(sale.status)
    && !Number.isNaN(saleDate.getTime())
    && saleDate >= range.start
    && saleDate < range.end;
}

function toLocalDayKey(date: Date) {
  const year = date.getFullYear();
  const month = String(date.getMonth() + 1).padStart(2, "0");
  const day = String(date.getDate()).padStart(2, "0");
  return `${year}-${month}-${day}`;
}

export function aggregateSalesByDay(sales: RegisteredSale[], range: SalesRange): SalesDay[] {
  const days: SalesDay[] = [];
  for (const cursor = new Date(range.start); cursor < range.end; cursor.setDate(cursor.getDate() + 1)) {
    days.push({ date: new Date(cursor), amount: 0, count: 0 });
  }

  const dayIndexes = new Map(days.map((point, index) => [toLocalDayKey(point.date), index]));
  for (const sale of sales) {
    if (!isIncludedSale(sale, range)) continue;
    const saleDate = new Date(sale.sale_date);
    const index = dayIndexes.get(toLocalDayKey(saleDate));
    if (index === undefined) continue;
    days[index].amount += Number(sale.total_amount ?? 0);
    days[index].count += 1;
  }
  return days;
}

export function totalRegisteredSales(sales: RegisteredSale[]): number {
  return sales.reduce((sum, sale) => sum + Number(sale.total_amount ?? 0), 0);
}
