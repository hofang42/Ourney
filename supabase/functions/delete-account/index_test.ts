import { reauthGate } from "./index.ts";

Deno.test("reauth gate requires an explicit decision and recovers on the next request", async () => {
  for (const recordFailure of [false, true]) {
    for (const [result, status] of [
      [new Error("offline"), 503], [{ data: true, error: {} }, 503], [{ data: null }, 503],
      [{ data: false }, 429], [{ data: true }, undefined],
    ] as const) {
      const admin = { rpc: async (_name: string, args: { p_record_failure: boolean }) => {
        if (args.p_record_failure !== recordFailure) throw new Error("wrong mode");
        if (result instanceof Error) throw result;
        return result;
      } } as unknown as Parameters<typeof reauthGate>[0];
      const response = await reauthGate(admin, "user", recordFailure);
      if (response?.status !== status) throw new Error("unexpected reauthentication decision");
    }
  }
});
