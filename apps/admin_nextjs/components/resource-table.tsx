'use client';

import { useDeferredValue, useMemo, useState } from 'react';
import { Status } from './ui';

const pageSize = 10;
const attentionStates = ['Pending', 'Attention', 'Requested', 'Under review', 'Needs domain approval', 'Do not publish'];
const positiveStates = ['Active', 'Verified', 'Published', 'Confirmed', 'Enabled', 'Completed'];

export function ResourceTable({ columns, rows }: { columns: string[]; rows: string[][] }) {
  const [query, setQuery] = useState('');
  const [statusOnly, setStatusOnly] = useState(false);
  const [page, setPage] = useState(0);
  const deferredQuery = useDeferredValue(query.trim().toLocaleLowerCase());
  const filteredRows = useMemo(() => rows.filter((row) => {
    const matchesQuery = !deferredQuery || row.some((cell) => cell.toLocaleLowerCase().includes(deferredQuery));
    const lastCell = row.at(-1) ?? '';
    return matchesQuery && (!statusOnly || attentionStates.some((value) => lastCell.includes(value)));
  }), [deferredQuery, rows, statusOnly]);
  const pageCount = Math.max(1, Math.ceil(filteredRows.length / pageSize));
  const safePage = Math.min(page, pageCount - 1);
  const visibleRows = filteredRows.slice(safePage * pageSize, (safePage + 1) * pageSize);

  function exportCsv() {
    // Supplier/farm names are user content, not spreadsheet formulas.
    const quote = (value: string) => `"${(/^[\s]*[=+@-]/.test(value) ? `'${value}` : value).replaceAll('"', '""')}"`;
    const csv = [columns, ...filteredRows].map((row) => row.map(quote).join(',')).join('\n');
    const url = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' }));
    const anchor = document.createElement('a');
    anchor.href = url;
    anchor.download = `aqualedger-export-${new Date().toISOString().slice(0, 10)}.csv`;
    anchor.click();
    URL.revokeObjectURL(url);
  }

  return <div className="table-card">
    <div className="table-toolbar">
      <label className="search-field">⌕
        <input
          aria-label="Search in this view"
          value={query}
          placeholder="Search in this view"
          onChange={(event) => { setQuery(event.target.value); setPage(0); }}
        />
      </label>
      <div>
        <button className={`button button-secondary ${statusOnly ? 'button-active' : ''}`} aria-pressed={statusOnly} onClick={() => { setStatusOnly((value) => !value); setPage(0); }}>Needs attention</button>
        <button className="button button-secondary" onClick={exportCsv} disabled={filteredRows.length === 0}>Export CSV</button>
      </div>
    </div>
    <div className="table-scroll">
      <table>
        <thead><tr>{columns.map((column) => <th key={column}>{column}</th>)}</tr></thead>
        <tbody>
          {visibleRows.map((row, index) => <tr key={`${safePage}-${index}`}>{row.map((cell, cellIndex) => <td key={cellIndex}>
            {cellIndex === row.length - 1 && positiveStates.some((value) => cell.includes(value))
              ? <Status tone="good">{cell}</Status>
              : cellIndex === row.length - 1 && attentionStates.some((value) => cell.includes(value))
                ? <Status tone="warning">{cell}</Status>
                : cell}
          </td>)}</tr>)}
        </tbody>
      </table>
      {visibleRows.length === 0 && <div className="table-empty"><strong>No matching records</strong><span>Try a different search or clear the attention filter.</span></div>}
    </div>
    <div className="pagination">
      <span>{filteredRows.length === 0 ? '0 records' : `${safePage * pageSize + 1}–${Math.min((safePage + 1) * pageSize, filteredRows.length)} of ${filteredRows.length}`}</span>
      <div>
        <button onClick={() => setPage((value) => Math.max(0, value - 1))} disabled={safePage === 0}>Previous</button>
        <button onClick={() => setPage((value) => Math.min(pageCount - 1, value + 1))} disabled={safePage >= pageCount - 1}>Next</button>
      </div>
    </div>
  </div>;
}
