import { beforeEach, describe, expect, it, vi } from "vitest";
import { businessError } from "@/lib/errors";
import type { QueuedReceipt } from "@/lib/retention-pure";

/**
 * Cola de comprobantes (H31b): se borran en tandas de 50, cada tanda se marca
 * procesada y, si algo falla, se sabe en qué paso y cuántos ya se borraron.
 *
 * D97 (docs/09; F-373, migración 20261030135000): la marca va por la RPC
 * `mark_receipts_removed`, que deja la bitácora, y ya no por un UPDATE de la
 * tabla (nadie la escribe por la API). Antes este doble imitaba
 * `from().update().in()`; ahora imita `rpc()`. Lo que se prueba es lo mismo,
 * más el `{ok:false}` de la base, que llega como error de negocio.
 */
const remove = vi.hoisted(() => vi.fn());
const mark = vi.hoisted(() => vi.fn());
vi.mock("@/lib/supabase/client", () => ({
  createClient: () => ({
    storage: { from: () => ({ remove }) },
    rpc: mark,
  }),
}));

const { deleteQueuedReceipts } = await import("@/lib/services/retention");

const queue = (n: number): QueuedReceipt[] =>
  Array.from({ length: n }, (_, i) => ({
    id: i + 1,
    path: `pedidos/${i + 1}.jpg`,
    reason: "cuenta_eliminada",
    requested_at: "2026-10-01T00:00:00Z",
  }));

beforeEach(() => {
  remove.mockReset().mockResolvedValue({ error: null });
  mark.mockReset().mockResolvedValue({ data: { ok: true, marked: 50 }, error: null });
});

describe("deleteQueuedReceipts", () => {
  it("borra en tandas de 50 y marca cada tanda", async () => {
    const res = await deleteQueuedReceipts(queue(120));
    expect(res).toEqual({ removed: 120, failedAt: null, error: null });
    expect(remove).toHaveBeenCalledTimes(3);
    expect(remove.mock.calls[0][0]).toHaveLength(50);
    expect(remove.mock.calls[2][0]).toHaveLength(20);
    expect(mark).toHaveBeenCalledTimes(3);
    expect(mark).toHaveBeenNthCalledWith(1, "mark_receipts_removed", {
      p_ids: queue(50).map((q) => q.id),
    });
  });

  it("si el bucket falla, para y no marca esa tanda", async () => {
    remove
      .mockResolvedValueOnce({ error: null })
      .mockResolvedValueOnce({ error: { message: "storage" } });
    const res = await deleteQueuedReceipts(queue(80));
    expect(res.failedAt).toBe("storage");
    expect(res.removed).toBe(50);
    expect(mark).toHaveBeenCalledTimes(1);
  });

  it("si no se puede marcar la cola, lo dice", async () => {
    mark.mockResolvedValueOnce({ data: null, error: { message: "rls" } });
    const res = await deleteQueuedReceipts(queue(10));
    expect(res).toMatchObject({ removed: 0, failedAt: "queue" });
  });

  it("si la base no la marca ({ok:false}), para y trae su mensaje tal cual", async () => {
    const message = "Solo el dueño marca los comprobantes borrados.";
    mark.mockResolvedValueOnce({
      data: { ok: false, error: "forbidden", message },
      error: null,
    });
    const res = await deleteQueuedReceipts(queue(60));
    expect(res).toEqual({ removed: 0, failedAt: "queue", error: businessError(message) });
    expect(remove).toHaveBeenCalledTimes(1);
  });
});
