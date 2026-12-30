import React from 'react';
import './skeleton.css';

export function Skeleton({className='',style}) {
  return <span aria-hidden="true" className={`skeleton ${className}`} style={style}/>;
}

function LoadingRegion({label,children,className=''}) {
  return <div className={`skeleton-region ${className}`} role="status" aria-label={label} aria-busy="true"><span className="skeleton-sr-only">{label}</span><div aria-hidden="true">{children}</div></div>;
}

export function TableSkeleton({rows=6,columns=5,label='Loading records',toolbar=false}) {
  return <LoadingRegion label={label} className="skeleton-table">
    {toolbar&&<div className="skeleton-toolbar"><Skeleton className="skeleton-search"/><Skeleton className="skeleton-action"/></div>}
    <div className="skeleton-table-header" style={{'--skeleton-columns':columns}}>{Array.from({length:columns},(_,index)=><Skeleton key={index} className="skeleton-line"/>)}</div>
    {Array.from({length:rows},(_,row)=><div className="skeleton-table-row" key={row} style={{'--skeleton-columns':columns}}>{Array.from({length:columns},(_,column)=><div className="skeleton-cell" key={column}><Skeleton className="skeleton-line" style={{width:column===0?'75%':`${55+(row+column)%3*15}%`}}/>{column===0&&<Skeleton className="skeleton-line skeleton-line-small"/>}</div>)}</div>)}
  </LoadingRegion>;
}

export function CardsSkeleton({count=4,label='Loading cards'}) {
  return <LoadingRegion label={label}><div className="skeleton-card-grid">{Array.from({length:count},(_,index)=><div className="panel skeleton-card" key={index}><div className="skeleton-card-top"><Skeleton className="skeleton-line"/><Skeleton className="skeleton-icon"/></div><Skeleton className="skeleton-value"/><Skeleton className="skeleton-line skeleton-line-small"/></div>)}</div></LoadingRegion>;
}

export function DashboardSkeleton({count=4,label='Loading dashboard'}) {
  return <div className="skeleton-page"><CardsSkeleton count={count} label={label}/><section className="panel"><TableSkeleton toolbar columns={5} label="Loading dashboard records"/></section></div>;
}

export function FormSkeleton({fields=4,label='Loading form'}) {
  return <LoadingRegion label={label} className="skeleton-form"><Skeleton className="skeleton-title"/><div className="form-grid">{Array.from({length:fields},(_,index)=><div className="skeleton-field" key={index}><Skeleton className="skeleton-line skeleton-line-small"/><Skeleton className="skeleton-input"/></div>)}</div><Skeleton className="skeleton-action"/></LoadingRegion>;
}

export function ListSkeleton({count=4,label='Loading items'}) {
  return <LoadingRegion label={label} className="skeleton-list">{Array.from({length:count},(_,index)=><div className="skeleton-list-item" key={index}><Skeleton className="skeleton-icon"/><div className="skeleton-list-text"><Skeleton className="skeleton-line"/><Skeleton className="skeleton-line skeleton-line-small"/></div></div>)}</LoadingRegion>;
}

export function BoardSkeleton() {
  return <LoadingRegion label="Loading applications"><div className="skeleton-board">{Array.from({length:4},(_,index)=><div className="kanban-column" key={index}><Skeleton className="skeleton-title"/>{[0,1].map(card=><div className="kanban-card skeleton-card" key={card}><Skeleton className="skeleton-icon"/><Skeleton className="skeleton-line"/><Skeleton className="skeleton-line skeleton-line-small"/></div>)}</div>)}</div></LoadingRegion>;
}

export function PageSkeleton({view}) {
  if(view==='pipeline')return <BoardSkeleton/>;
  if(['members','add-company','view-company','add-application','import-companies'].includes(view))return <section className="panel"><FormSkeleton label={view==='members'?'Loading profile':'Loading form'}/></section>;
  if(view==='data')return <CardsSkeleton label="Loading your data"/>;
  return <section className="panel"><TableSkeleton toolbar columns={view==='companies'?8:5} label={view==='companies'?'Loading company directory':'Loading records'}/></section>;
}
