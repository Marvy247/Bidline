import type { Metadata } from "next"

import { JudgeDashboard } from "@/components/bidline/judge-dashboard"

export const metadata: Metadata = {
  title: "Bidline — Judge replay",
  description:
    "Replay a recorded cross-chain liquidation auction: Base → Reactive Lasna → Unichain → Base. The borrower keeps the surplus.",
}

export default function JudgePage() {
  return <JudgeDashboard />
}
