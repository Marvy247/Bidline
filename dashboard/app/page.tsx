import type { Metadata } from "next"

import { JudgeDashboard } from "@/components/bidline/judge-dashboard"

export const metadata: Metadata = {
  title: "Bidline — Liquidations become global auctions",
  description:
    "A Reactive Omni protocol that opens a cross-chain liquidation auction in ~2 seconds and returns the surplus to the borrower.",
}

export default function HomePage() {
  return <JudgeDashboard />
}
