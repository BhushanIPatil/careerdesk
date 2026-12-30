import React, { useEffect, useState } from 'react';
import { LoaderCircle, ShieldCheck } from 'lucide-react';
import { configured, supabase } from './supabase';
import App from './App';
import { configureUser } from './storage';
import PasswordField from './components/PasswordField';
import {FormSkeleton} from './components/Skeleton';

function AuthCard({ children }) {
  return <div className="auth-page"><section className="auth-card"><div className="auth-brand"><img src="/careerdesk-logo-v2.png" alt="" width={44} height={44}/> careerdesk.</div>{children}<p className="auth-foot"><ShieldCheck size={16}/> Your private company directory and personal job search.</p></section></div>;
}

export default function Auth() {
  const [session, setSession] = useState(null);
  const [loading, setLoading] = useState(true);
  const [mode, setMode] = useState(location.pathname === '/reset-password' ? 'reset' : 'signin');
  const [email, setEmail] = useState(''), [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false), [error, setError] = useState('');
  useEffect(() => {
    if (!configured) { setLoading(false); return; }
    let active = true;
    const { data: { subscription } } = supabase.auth.onAuthStateChange((event, next) => {
      if (!active) return;
      configureUser(next?.user.id);
      setSession(next); setLoading(false);
      if (event === 'PASSWORD_RECOVERY') setMode('reset');
      if (event === 'SIGNED_OUT') { setMode('signin'); setPassword(''); }
    });
    supabase.auth.getSession().then(({ data, error }) => {
      if (!active) return;
      if (error) setError(error.message);
      configureUser(data.session?.user.id);
      setSession(data.session); setLoading(false);
    }).catch(e => { if (active) { setError(e.message); setLoading(false); } });
    return () => { active = false; subscription.unsubscribe(); };
  }, []);

  if (!configured) return <AuthCard><h1>Connect CareerDesk</h1><p>Set <code>VITE_SUPABASE_URL</code> and <code>VITE_SUPABASE_PUBLISHABLE_KEY</code> in your environment, then restart the development server or redeploy.</p><p>Run the SQL migrations in Supabase first. The README includes the complete setup steps.</p></AuthCard>;
  if (loading) return <AuthCard><FormSkeleton fields={2} label="Loading your session"/></AuthCard>;

  async function signOut() {
    setBusy(true); setError('');
    try {
      const { error } = await supabase.auth.signOut({ scope: 'local' });
      if (error) throw error;
    } catch (e) { setError(e.message); } finally { setBusy(false); }
  }

  if (session && mode !== 'reset') return <><App key={session.user.id} user={session.user} onSignOut={signOut}/>{error && <div className="auth-session-error" role="alert">{error}<button onClick={() => setError('')}>Dismiss</button></div>}</>;

  async function submit(event) {
    event.preventDefault(); setBusy(true); setError('');
    try {
      let result;
      if (mode === 'reset') {
        if (!session) throw Error('Open a valid password-reset link or contact your administrator.');
        result = await supabase.auth.updateUser({ password });
        if (result.error) throw result.error;
        setPassword(''); setMode('signin'); history.replaceState(null, '', '/');
      } else {
        result = await supabase.auth.signInWithPassword({ email, password });
        if (result.error) throw result.error;
        setPassword('');
      }
    } catch (e) { setError(e.message || 'Could not complete this request. Please try again.'); }
    finally { setBusy(false); }
  }
  const changing = mode === 'reset' && Boolean(session);
  const resetWithoutSession = mode === 'reset' && !session;
  const title = mode === 'reset' ? 'Choose a new password' : 'Welcome back';
  return <AuthCard><h1>{title}</h1><p>Manage your job search and pick up where you left off, on any device.</p>
    {resetWithoutSession?<><p className="info-note" role="status">Open a valid password-reset link or contact your administrator.</p><button type="button" className="text-button" onClick={()=>{setMode('signin');setError('');setPassword('');history.replaceState(null,'','/');}}>Back to sign in</button></>:<form className="auth-form" onSubmit={submit}>
      {!changing && <label className="field"><span>Email address</span><input type="email" autoComplete="email" required value={email} onChange={e => setEmail(e.target.value)}/></label>}
      <PasswordField key={mode} label={changing?'New password':'Password'} autoComplete={changing?'new-password':'current-password'} required disabled={busy} minLength={changing?8:undefined} value={password} onChange={e=>setPassword(e.target.value)}/>
      {error && <p className="error-box" role="alert">{error}</p>}
      <button className="button primary" disabled={busy}>{busy ? <LoaderCircle size={16} className="spin"/> : null}{changing ? 'Update password' : 'Sign in'}</button>
    </form>}
  </AuthCard>;
}
