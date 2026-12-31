import React,{useEffect,useState} from 'react';
import {ChevronDown,Check,LoaderCircle} from 'lucide-react';

function PermissionSwitches({catalog,permissions,onChange,disabled}){
  const groups=new Map();
  for(const permission of catalog){
    const module=permission.split('.')[0];
    if(!groups.has(module))groups.set(module,[]);
    groups.get(module).push(permission);
  }
  return <>
    {[...groups].map(([module,items])=><section className="permission-category" key={module}>
        <h3>{module}</h3>
        <div className="permission-switch-grid">{items.map(key=>{
          const checked=permissions.includes(key);
          const words=key.slice(module.length+1).replaceAll('.',' ');
          const label=words.charAt(0).toUpperCase()+words.slice(1);
          return <label className="permission-switch-row" key={key}>
            <span>{label}</span>
            <span className="permission-switch-control">
              <input type="checkbox" role="switch" aria-label={`${module} ${label}`} checked={checked} disabled={disabled} onChange={event=>onChange(event.target.checked?[...permissions,key]:permissions.filter(value=>value!==key))}/>
              <span className="permission-switch-track" aria-hidden="true"/>
            </span>
          </label>;
        })}</div>
      </section>)}
  </>;
}

function RolePermissions({role,catalog,busy,onSave,onDelete}){
  const [draft,setDraft]=useState(()=>({...role}));
  const [saving,setSaving]=useState(false);
  useEffect(()=>setDraft({...role}),[role.id,role.version]);
  const admin=draft.kind==='admin';
  const dirty=draft.name!==role.name||draft.kind!==role.kind||draft.permissions.length!==role.permissions.length||draft.permissions.some(key=>!role.permissions.includes(key));
  async function submit(event){
    event.preventDefault();
    if(!dirty||busy||saving)return;
    setSaving(true);
    try{await onSave(draft);}finally{setSaving(false);}
  }
  return <details className="permission-role">
    <summary className="permission-role-heading">
      <span><strong>{role.name}</strong><small>{role.kind}</small></span>
      <span className="permission-role-count">{role.kind==='admin'?'Full workspace access':`${draft.permissions.length} permissions`}</span>
      <ChevronDown className="permission-chevron" size={20}/>
    </summary>
    <form className="permission-role-body" onSubmit={submit}>
      <fieldset className="permission-role-fields" disabled={busy||saving}>
        {!role.system_role&&<div className="form-grid permission-role-details">
          <label className="field"><span>Role name</span><input required value={draft.name} onChange={event=>setDraft(previous=>({...previous,name:event.target.value}))}/></label>
          <label className="field"><span>Role type</span><select value={draft.kind} onChange={event=>setDraft(previous=>({...previous,kind:event.target.value}))}>{['employee','client','designation','admin'].map(kind=><option key={kind} value={kind}>{kind}</option>)}</select></label>
        </div>}
        <PermissionSwitches catalog={catalog} permissions={admin?catalog:draft.permissions} disabled={admin||busy||saving} onChange={permissions=>setDraft(previous=>({...previous,permissions}))}/>
      </fieldset>
      <div className="permission-role-actions">
        {!role.system_role&&<button type="button" className="button danger ghost" disabled={busy||saving} onClick={()=>onDelete(role)}>Delete role</button>}
        <div>
          <button type="button" className="button secondary" disabled={busy||saving||!dirty} onClick={()=>setDraft({...role})}>Cancel</button>
          <button type="submit" className="button primary" disabled={busy||saving||!dirty}>{saving?<LoaderCircle size={16} className="spin"/>:<Check size={16}/>}Save permissions</button>
        </div>
      </div>
    </form>
  </details>;
}

export default function PermissionAccordion({roles,catalog,busy,onSave,onDelete}){
  return <section className="panel permission-role-list" aria-label="Roles and permissions">
    {roles.map(role=><RolePermissions key={role.id} role={role} catalog={catalog} busy={busy} onSave={onSave} onDelete={onDelete}/>)}
  </section>;
}
