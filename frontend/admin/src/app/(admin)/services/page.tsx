"use client";

import { useEffect, useState } from "react";
import {
  servicesApi,
  AdminApiError,
  type ServiceAdminOut,
  type ServiceSubmissionOut,
} from "@/lib/admin-api";
import { Boxes, RefreshCw, Trash2, Ban, Check, X, Clock, FileText } from "lucide-react";

type Tab = "services" | "submissions";

const SERVICE_STATUS_LABEL: Record<string, string> = {
  pending: "En attente",
  processing: "En cours",
  approved: "Approuvée",
  rejected: "Rejetée",
  manual_review: "Revue",
};

// ── Services tab ──────────────────────────────────────────────────────────────

function ServicesTab() {
  const [services, setServices] = useState<ServiceAdminOut[]>([]);
  const [loading,  setLoading]  = useState(true);
  const [expanded, setExpanded] = useState<string | null>(null);
  const [busyId,   setBusyId]   = useState<string | null>(null);
  const [err,      setErr]      = useState<string | null>(null);

  async function load() {
    setLoading(true); setErr(null);
    try { setServices(await servicesApi.list({ limit: 200 })); }
    catch (e) { setErr(e instanceof AdminApiError ? e.message : "Erreur"); }
    finally { setLoading(false); }
  }

  useEffect(() => { load(); }, []);

  async function handleDelete(s: ServiceAdminOut) {
    if (!confirm(`Supprimer le service "${s.name}" et toutes ses versions ?`)) return;
    setBusyId(s.id);
    try {
      await servicesApi.delete(s.id);
      setServices(prev => prev.filter(x => x.id !== s.id));
    } catch (e) {
      setErr(e instanceof AdminApiError ? e.message : "Erreur");
    } finally { setBusyId(null); }
  }

  async function handleYank(s: ServiceAdminOut, version: string) {
    const reason = window.prompt(`Motif du yank de ${s.name} v${version} :`);
    if (reason === null) return;
    setBusyId(`${s.id}:${version}`);
    try {
      await servicesApi.yankVersion(s.id, version, reason.trim() || undefined);
      setServices(prev => prev.map(x => x.id === s.id ? {
        ...x,
        versions: x.versions?.map(v => v.version === version ? { ...v, is_yanked: true, yanked_reason: reason.trim() || null } : v),
      } : x));
    } catch (e) {
      setErr(e instanceof AdminApiError ? e.message : "Erreur");
    } finally { setBusyId(null); }
  }

  return (
    <div>
      <div className="flex items-center justify-between mb-3">
        <p className="text-xs" style={{ color: "var(--text-3)" }}>
          Extensions XCore (xservices) — suppression et retrait de versions.
        </p>
        <button onClick={load} disabled={loading} className="btn-ghost btn-sm">
          <RefreshCw className={`w-3.5 h-3.5 ${loading ? "animate-spin" : ""}`} />
        </button>
      </div>

      {err && <p className="text-xs mb-3" style={{ color: "var(--signal-danger)" }}>{err}</p>}

      {loading ? (
        <div className="space-y-2">{Array.from({ length: 4 }).map((_, i) => <div key={i} className="skeleton h-16 rounded-lg" />)}</div>
      ) : services.length === 0 ? (
        <div className="py-16 text-center rounded-xl" style={{ border: "1px dashed var(--border)" }}>
          <Boxes className="w-8 h-8 mx-auto mb-3" style={{ color: "var(--text-3)", opacity: 0.4 }} />
          <p className="text-sm" style={{ color: "var(--text-3)" }}>Aucun service.</p>
        </div>
      ) : (
        <div className="space-y-2">
          {services.map(s => (
            <div key={s.id} className="panel p-4">
              <div className="flex items-center justify-between gap-3">
                <div className="min-w-0">
                  <div className="flex items-center gap-2">
                    <span className="font-display text-sm font-semibold">{s.name}</span>
                    <span className="mono-value text-[11px]" style={{ color: "var(--text-3)" }}>/{s.slug}</span>
                    {!s.is_published && <span className="badge-gray">non publié</span>}
                  </div>
                  <p className="text-xs mt-1 truncate" style={{ color: "var(--text-2)" }}>{s.description ?? "—"}</p>
                  <p className="mono-value text-[10px] mt-1" style={{ color: "var(--text-3)" }}>
                    {s.versions?.length ?? 0} version(s) · {s.install_count} install(s) · {s.avg_rating?.toFixed(1) ?? "—"} ★
                  </p>
                </div>
                <div className="flex items-center gap-2 flex-shrink-0">
                  {(s.versions?.length ?? 0) > 0 && (
                    <button
                      className="btn-ghost btn-xs"
                      onClick={() => setExpanded(expanded === s.id ? null : s.id)}
                    >
                      Versions
                    </button>
                  )}
                  <button
                    className="btn-danger btn-xs"
                    disabled={busyId === s.id}
                    onClick={() => handleDelete(s)}
                    title="Supprimer le service"
                  >
                    <Trash2 className="w-3 h-3" />
                  </button>
                </div>
              </div>

              {expanded === s.id && (
                <div className="mt-3 pt-3 space-y-1.5" style={{ borderTop: "1px solid var(--border)" }}>
                  {s.versions?.map(v => (
                    <div key={v.id} className="flex items-center justify-between text-xs">
                      <span className="mono-value">
                        v{v.version}
                        {v.is_yanked && <span style={{ color: "var(--signal-danger)" }}> (yank{v.yanked_reason ? ` : ${v.yanked_reason}` : ""})</span>}
                        {v.publish_status && v.publish_status !== "published" && (
                          <span style={{ color: "var(--text-3)" }}> · {v.publish_status}</span>
                        )}
                      </span>
                      <button
                        className="btn-danger btn-xs"
                        disabled={busyId === `${s.id}:${v.version}` || v.is_yanked}
                        onClick={() => handleYank(s, v.version)}
                        title="Retirer cette version"
                      >
                        <Ban className="w-3 h-3" /> Yank
                      </button>
                    </div>
                  ))}
                </div>
              )}
            </div>
          ))}
        </div>
      )}
    </div>
  );
}

// ── Submissions tab ───────────────────────────────────────────────────────────

function ServiceSubmissionsTab() {
  const [subs,    setSubs]    = useState<ServiceSubmissionOut[]>([]);
  const [loading, setLoading] = useState(true);
  const [status,  setStatus]  = useState("");
  const [busyId,  setBusyId]  = useState<string | null>(null);
  const [err,     setErr]     = useState<string | null>(null);
  const [report,  setReport]  = useState<{ id: string; data: Record<string, unknown> } | null>(null);

  async function load() {
    setLoading(true); setErr(null);
    try {
      setSubs(await servicesApi.listSubmissions({ status: status || undefined, limit: 200 }));
    } catch (e) { setErr(e instanceof AdminApiError ? e.message : "Erreur"); }
    finally { setLoading(false); }
  }

  useEffect(() => { load(); }, [status]);

  async function act(id: string, fn: () => Promise<unknown>) {
    setBusyId(id); setErr(null);
    try {
      await fn();
      await load();
    } catch (e) {
      setErr(e instanceof AdminApiError ? e.message : "Erreur");
    } finally { setBusyId(null); }
  }

  async function toggleReport(id: string) {
    if (report?.id === id) { setReport(null); return; }
    try {
      const data = await servicesApi.submissionReport(id);
      setReport({ id, data });
    } catch (e) {
      setErr(e instanceof AdminApiError ? e.message : "Erreur");
    }
  }

  return (
    <div>
      <div className="flex items-center justify-between mb-3">
        <select className="input text-xs" value={status} onChange={e => setStatus(e.target.value)} style={{ width: 180 }}>
          <option value="">Tous les statuts</option>
          {Object.entries(SERVICE_STATUS_LABEL).map(([v, l]) => <option key={v} value={v}>{l}</option>)}
        </select>
        <button onClick={load} disabled={loading} className="btn-ghost btn-sm">
          <RefreshCw className={`w-3.5 h-3.5 ${loading ? "animate-spin" : ""}`} />
        </button>
      </div>

      {err && <p className="text-xs mb-3" style={{ color: "var(--signal-danger)" }}>{err}</p>}

      {loading ? (
        <div className="space-y-2">{Array.from({ length: 4 }).map((_, i) => <div key={i} className="skeleton h-14 rounded-lg" />)}</div>
      ) : subs.length === 0 ? (
        <div className="py-16 text-center rounded-xl" style={{ border: "1px dashed var(--border)" }}>
          <ClipboardListIcon />
          <p className="text-sm" style={{ color: "var(--text-3)" }}>Aucune soumission.</p>
        </div>
      ) : (
        <div className="space-y-2">
          {subs.map(s => (
            <div key={s.id} className="panel p-4">
              <div className="flex items-center justify-between gap-3">
                <div className="min-w-0">
                  <div className="flex items-center gap-2">
                    <span className="font-display text-sm font-semibold">{s.service_name}</span>
                    <span className="mono-value text-[11px]" style={{ color: "var(--text-3)" }}>v{s.service_version}</span>
                    <span className="badge-gray">{SERVICE_STATUS_LABEL[s.status] ?? s.status}</span>
                    {s.anomaly_score != null && (
                      <span className="mono-value text-[10px]" style={{ color: s.anomaly_score >= 50 ? "var(--signal-danger)" : s.anomaly_score >= 20 ? "var(--signal-warn)" : "var(--signal-ok)" }}>
                        score {s.anomaly_score}
                      </span>
                    )}
                  </div>
                  <p className="mono-value text-[10px] mt-1" style={{ color: "var(--text-3)" }}>
                    {new Date(s.created_at).toLocaleString("fr-FR")} {s.github_repo ? `· ${s.github_repo}` : ""}
                  </p>
                </div>
                <div className="flex items-center gap-1.5 flex-shrink-0">
                  {s.status === "manual_review" && (
                    <button
                      className="btn-success btn-xs"
                      disabled={busyId === s.id}
                      onClick={() => act(s.id, () => servicesApi.approveSubmission(s.id))}
                      title="Approuver"
                    ><Check className="w-3 h-3" /></button>
                  )}
                  {(s.status === "manual_review" || s.status === "approved") && (
                    <button
                      className="btn-danger btn-xs"
                      disabled={busyId === s.id}
                      onClick={() => {
                        const reason = window.prompt(`Motif du rejet de ${s.service_name} v${s.service_version} (requis) :`);
                        if (reason === null) return;
                        if (!reason.trim()) { setErr("Motif requis"); return; }
                        act(s.id, () => servicesApi.rejectSubmission(s.id, reason.trim()));
                      }}
                      title="Rejeter"
                    ><X className="w-3 h-3" /></button>
                  )}
                  <button className="btn-ghost btn-xs" onClick={() => toggleReport(s.id)} title="Rapport pipeline">
                    <FileText className="w-3 h-3" />
                  </button>
                </div>
              </div>
              {report?.id === s.id && (
                <pre className="mt-3 p-3 rounded text-[11px] overflow-auto max-h-64"
                  style={{ background: "var(--surface-2)", border: "1px solid var(--border)" }}>
                  {JSON.stringify(report.data, null, 2)}
                </pre>
              )}
            </div>
          ))}
        </div>
      )}
    </div>
  );
}

function ClipboardListIcon() {
  return <Clock className="w-8 h-8 mx-auto mb-3" style={{ color: "var(--text-3)", opacity: 0.4 }} />;
}

// ── Page ──────────────────────────────────────────────────────────────────────

export default function ServicesPage() {
  const [tab, setTab] = useState<Tab>("services");

  return (
    <div>
      <div className="page-header">
        <h1 className="page-title"><span className="page-title-prefix">/</span>Services</h1>
        <div className="flex gap-1">
          {([["services", "Services"], ["submissions", "Submissions"]] as [Tab, string][]).map(([t, label]) => (
            <button
              key={t}
              onClick={() => setTab(t)}
              className={tab === t ? "btn-primary btn-sm" : "btn-ghost btn-sm"}
            >
              {label}
            </button>
          ))}
        </div>
      </div>
      <div className="page-content">
        {tab === "services" ? <ServicesTab /> : <ServiceSubmissionsTab />}
      </div>
    </div>
  );
}
