'use client';

import { useActionState } from 'react';
import { reviewHatcheryRequest, type HatcheryReviewState } from '@/app/(dashboard)/hatchery-request-actions';
import { Status } from './ui';

export type HatcheryRequestRow = {
  id: string;
  hatchery_name: string;
  contact_person: string;
  mobile: string;
  location: string;
  full_address: string | null;
  registration_number: string | null;
  supports_vannamei: boolean;
  supports_tiger: boolean;
  applicant_notes: string | null;
  status: 'PENDING' | 'APPROVED' | 'REJECTED';
  submitted_at: string;
  review_note: string | null;
};

const initial: HatcheryReviewState = {};

export function HatcheryRequestList({rows, demo}:{rows:HatcheryRequestRow[]; demo:boolean}) {
  const [state, action, pending] = useActionState(reviewHatcheryRequest, initial);
  if (!rows.length) return <div className="table-card table-empty"><strong>No hatchery applications</strong><span>New join requests will appear here.</span></div>;
  return <>
    {state.message && <div className="form-success">{state.message}</div>}
    {state.error && <div className="form-error">{state.error}</div>}
    <div className="application-grid">
      {rows.map(row => <article className="application-card" key={row.id}>
        <div className="application-card-head">
          <div><h2>{row.hatchery_name}</h2><p>{row.location} · {row.mobile}</p></div>
          <Status tone={row.status === 'APPROVED' ? 'good' : row.status === 'REJECTED' ? 'danger' : 'warning'}>{row.status}</Status>
        </div>
        <dl className="application-details">
          <div><dt>Contact person</dt><dd>{row.contact_person}</dd></div>
          <div><dt>Species</dt><dd>{[row.supports_vannamei && 'Vannamei', row.supports_tiger && 'Tiger'].filter(Boolean).join(' · ')}</dd></div>
          <div><dt>Registration</dt><dd>{row.registration_number || 'Not supplied'}</dd></div>
          <div><dt>Submitted</dt><dd>{new Date(row.submitted_at).toLocaleString('en-IN')}</dd></div>
          {row.full_address && <div className="application-wide"><dt>Address</dt><dd>{row.full_address}</dd></div>}
          {row.applicant_notes && <div className="application-wide"><dt>Applicant note</dt><dd>{row.applicant_notes}</dd></div>}
          {row.review_note && <div className="application-wide"><dt>Review note</dt><dd>{row.review_note}</dd></div>}
        </dl>
        {row.status === 'PENDING' && <form action={action} className="application-actions">
          <input type="hidden" name="requestId" value={row.id}/>
          <label>Rejection reason
            <input name="reason" maxLength={1000} placeholder="Required only when rejecting" disabled={pending || demo}/>
          </label>
          <div>
            <button className="button button-secondary danger-button" name="decision" value="reject" disabled={pending || demo}>Reject</button>
            <button className="button button-primary" name="decision" value="approve" disabled={pending || demo}>Approve & list</button>
          </div>
        </form>}
      </article>)}
    </div>
  </>;
}
