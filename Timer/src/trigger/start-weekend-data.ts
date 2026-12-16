import { AbortTaskRunError, schedules } from "@trigger.dev/sdk";

const WORKFLOW = "https://api.github.com/repos/MarcusLai07/f1-pitwall/actions/workflows/weekend-data.yml";

/** Starts the GitHub workflow that rebuilds the race brief's data, which says why it has no schedule of its own */
export const startWeekendData = schedules.task({
  id: "start-weekend-data",
  cron: {
    pattern: "*/15 * * * *",
    environments: ["PRODUCTION"], // or `trigger.dev dev` would start it a second time
  },
  retry: { maxAttempts: 3 },
  run: async () => {
    const token = process.env.PITWALL_GITHUB_TOKEN;
    if (!token) throw new AbortTaskRunError("PITWALL_GITHUB_TOKEN isn't set in this environment.");

    const res = await fetch(`${WORKFLOW}/dispatches`, {
      method: "POST",
      headers: { Authorization: `Bearer ${token}`, Accept: "application/vnd.github+json" },
      body: JSON.stringify({ ref: "main" }),
      signal: AbortSignal.timeout(10_000),
    });
    if (res.ok) return;
    const why = `GitHub answered ${res.status}: ${await res.text()}`;
    // An expired token or a disabled workflow stays that way, so only GitHub's own errors are tried again
    throw res.status >= 500 ? new Error(why) : new AbortTaskRunError(why);
  },
});
