import run001 from "@/data/runs/001.json"
import run002 from "@/data/runs/002.json"
import run003 from "@/data/runs/003.json"
import type { Run } from "@/lib/run"

const runs = [run001, run002, run003] as unknown as Run[]

export const latestRun: Run = runs[0]
export const fallbackRun: Run = runs[1]
export const slashRun: Run = runs[2]

export function getRun(runId: string | null | undefined): Run {
  return runs.find((run) => run.runId === runId) ?? latestRun
}

export function getRuns(): Run[] {
  return runs
}
