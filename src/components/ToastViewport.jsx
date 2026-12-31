import React,{useEffect,useSyncExternalStore} from 'react';
import {createPortal} from 'react-dom';
import {CheckCircle2,AlertTriangle,XCircle,X} from 'lucide-react';
import {subscribeToToasts,getToasts,dismissToast,showToast} from '../notifications';
import './toasts.css';

const variants = {
  success:{title:'Success',Icon:CheckCircle2},
  warning:{title:'Attention needed',Icon:AlertTriangle},
  error:{title:'Something went wrong',Icon:XCircle},
};

export default function ToastViewport(){
  const notifications=useSyncExternalStore(subscribeToToasts,getToasts);
  useEffect(()=>{
    const reportInvalid=event=>{
      if(!event.target.form)return;
      showToast('Please complete the required fields and correct any invalid values.','warning');
    };
    document.addEventListener('invalid',reportInvalid,true);
    return ()=>document.removeEventListener('invalid',reportInvalid,true);
  },[]);
  return createPortal(<div className="notification-stack" aria-label="Notifications">
    {notifications.map(({id,message,type,duration})=>{
      const {title,Icon}=variants[type];
      return <article key={id} className={`notification-card notification-${type}`} role={type==='error'?'alert':'status'}>
        <span className="notification-icon"><Icon size={22}/></span>
        <div className="notification-content"><strong>{title}</strong><p>{message}</p></div>
        <button type="button" className="notification-close" aria-label="Dismiss notification" onClick={()=>dismissToast(id)}><X size={17}/></button>
        <span aria-hidden="true" className="notification-progress" style={{animationDuration:`${duration}ms`}}/>
      </article>;
    })}
  </div>,document.body);
}
