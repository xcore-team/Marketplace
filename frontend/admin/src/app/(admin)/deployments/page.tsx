"use client";

import { useEffect, useState } from "react";
import {
  deploymentsApi,
  AdminApiError,
  type DeploymentAdminOut,
} from "@/lib/admin-api";
import { Server, RefreshCw, Trash2 } from "lucide-react";

const STATUS_LABEL: Record<string, string> = {
  pending: "En attente",
  running: "En cours",
  success: "Succès",
  failed: "Échoué",
  deployed: "Déployé",
};

const STATUS_CLS: Record<string, string> = {
  success: "status-approved",
  deployed: "status-approved",
  failed: "status-rejected",
  running: "status-processing",
  pending: "status-pending",
};

export default function DeploymentsPage() {
  const [items,    setItems]    = useState<DeploymentAdminOut[]>([]);
  const [total,    setTotal]    = useState(0);
  const [loading,  setLoading]  = useState(true);
  const [status,   setStatusF]  = useState("");
  const [kind,     setKindF]    = useState("");
  const [busy,     setBusy]     = useState(false);
  const [err,      setErr]      = useState<string | null>(null);

  async function load() {
    setLoading(true); setErr(null);
    try {
      const res = await deploymentsApi.list({
        status: status || undefined,
        kind: kind || undefined,
        limit: 100,
      });
      setItems(res.items);
      setTotal(res.total);
    } catch (e) {
      setErr(e instanceof AdminApiError ? e.message : "Erreur");
    } finally { setLoading(false); }
  }

  useEffect(() => { load(); }, [status, kind]);

  async function handlePurge() {
    const keep = window.prompt("Combien de déploiements conserver par bucket ? (défaut : garde les 50 plus récents)", "50");
    if (keep === null) return;
    setBusy(true); setErr(null);
    try {
      const res = await deploymentsApi.purge({ keep_per_bucket: Number(keep) || undefined });
      alert(`${res.deleted} déploiement(s) supprimé(s).`);
      await load();
    } catch (e) {
      setErr(e instanceof AdminApiError ? e.message : "Erreur");
    } finally { setBusy(false); }
  }

  return (
    <div>
      <div className="page-header">
        <div className="flex items-center gap-3">
          <h1 className="page-title"><span className="page-title-prefix">/</span>Deployments</h1>
          {!loading && <span className="badge-gray mono-value" style={{ fontSize: 10 }}>{total}</span>}
        </div>
        <div className="flex items-center gap-2">
          <select className="input text-xs" value={kind} onChange={e => setKindF(e.target.value)} style={{ width: 130 }}>
            <option value="">Tous kinds</option>
            <option value="plugin">plugin</option>
            <option value="service">service</option>
            <option value="xdeploy">xdeploy</option>
          </select>
          <select className="input text-xs" value={status} onChange={e => setStatusF(e.target.value)} style={{ width: 150 }}>
            <option value="">Tous statuts</option>
            {Object.entries(STATUS_LABEL).map(([v, l]) => <option key={v} value={v}>{l}</option>)}
          </select>
          <button onClick={load} disabled={loading} className="btn-ghost btn-sm">
            <RefreshCw className={`w-3.5 h-3.5 ${loading ? "animate-spin" : ""}`} />
          </button>
          <button onClick={handlePurge} disabled={busy} className="btn-danger btn-sm">
            <Trash2 className="w-3.5 h-3.5" /> Purge
          </button>
        </div>
      </div>

      <div className="page-content">
        {err && <p className="text-xs mb-3" style={{ color: "var(--signal-danger)" }}>{err}</p>}

        {loading ? (
          <div className="space-y-2">{Array.from({ length: 5 }).map((_, i) => <div key={i} className="skeleton h-14 rounded-lg" />)}</div>
        ) : items.length === 0 ? (
          <div className="py-16 text-center rounded-xl" style={{ border: "1px dashed var(--border)" }}>
            <Server className="w-8 h-8 mx-auto mb-3" style={{ color: "var(--text-3)", opacity: 0.4 }} />
            <p className="text-sm" style={{ color: "var(--text-3)" }}>Aucun déploiement.</p>
          </div>
        ) : (
          <div className="panel overflow-x-auto">
            <table className="w-full text-sm">
              <thead>
                <tr style={{ borderBottom: "1px solid var(--border)" }}>
                  {["Kind", "Slug", "Version", "Statut", "Hôte", "Déployeur", "Début", "Fin", "Erreur"].map(h => (
                    <th key={h} className="text-left mono-value text-[10px] uppercase tracking-widest px-4 py-2.5" style={{ color: "var(--text-3)" }}>{h}</th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {items.map(d => (
                  <tr key={d.id} className="data-row" style={{ borderBottom: "1px solid var(--border)" }}>
                    <td className="px-4 py-2.5 mono-value text-xs">{d.kind}</td>
                    <td className="px-4 py-2.5 font-semibold text-xs">{d.slug}</td>
                    <td className="px-4 py-2.5 mono-value text-xs" style={{ color: "var(--text-3)" }}>{d.version ?? "—"}</td>
                    <td className="px-4 py-2.5">
                      <span className={STATUS_CLS[d.status] ?? "badge-gray"}>
                        {STATUS_LABEL[d.status] ?? d.status}
                      </span>
                    </td>
                    <td className="px-4 py-2.5 mono-value text-[11px]" style={{ color: "var(--text-3)" }}>{d.host_id ?? "—"}</td>
                    <td className="px-4 py-2.5 text-xs" style={{ color: "var(--text-2)" }}>{d.deployer_email ?? d.deployer_id}</td>
                    <td className="px-4 py-2.5 mono-value text-[11px]" style={{ color: "var(--text-3)" }}>
                      {d.started_at ? new Date(d.started_at).toLocaleString("fr-FR") : "—"}
                    </td>
                    <td className="px-4 py-2.5 mono-value text-[11px]" style={{ color: "var(--text-3)" }}>
                      {d.completed_at ? new Date(d.completed_at).toLocaleString("fr-FR") : "—"}
                    </td>
                    <td className="px-4 py-2.5 text-[11px] max-w-[200px] truncate" style={{ color: "var(--signal-danger)" }} title={d.error_message ?? ""}>
                      {d.error_message ?? "—"}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </div>
  );
}
