import React, { useEffect, useState } from 'react';
import { BriefcaseBusiness, LoaderCircle, ShieldCheck } from 'lucide-react';
import { configured, supabase } from './supabase';
import App from './App';
import { configureWorkspace } from './storage';

function AuthCard({ children }) {
  return <div className="auth-page"><section className="auth-card"><div className="auth-brand"><BriefcaseBusiness size={28}/> careerdesk.</div>{children}<p className="auth-foot"><ShieldCheck size={16}/> Your companies. Your connections. One private workspace.</p></section></div>;
}

export default function Auth() {
  const [session, setSession] = useState(null);
  const [loading, setLoading] = useState(true);
  const [mode, setMode] = useState(location.pathname === '/reset-password' ? 'reset' : 'signin');
  const [email, setEmail] = useState(''), [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false), [error, setError] = useState(''), [message, setMessage] = useState('');
  useEffect(() => {
    if (!configured) { setLoading(false); return; }
    let active = true;
    const { data: { subscription } } = supabase.auth.onAuthStateChange((event, next) => {
      if (!active) return;
      configureWorkspace(next?.user.id);
      setSession(next); setLoading(false);
      if (event === 'PASSWORD_RECOVERY') setMode('reset');
      if (event === 'SIGNED_OUT') { setMode('signin'); setPassword(''); }
    });
    supabase.auth.getSession().then(({ data, error }) => {
      if (!active) return;
      if (error) setError(error.message);
      configureWorkspace(data.session?.user.id);
      setSession(data.session); setLoading(false);
    }).catch(e => { if (active) { setError(e.message); setLoading(false); } });
    return () => { active = false; subscription.unsubscribe(); };
  }, []);

  if (!configured) return <AuthCard><h1>Connect your workspace</h1><p>Set <code>VITE_SUPABASE_URL</code> and <code>VITE_SUPABASE_PUBLISHABLE_KEY</code> in your environment, then restart the development server or redeploy.</p><p>Run the SQL migration in Supabase first. The README includes the complete setup steps.</p></AuthCard>;
  if (loading) return <AuthCard><LoaderCircle className="spin"/> Opening your workspace…</AuthCard>;

  async function signOut() {
    setBusy(true); setError('');
    try {
      const { error } = await supabase.auth.signOut({ scope: 'local' });
      if (error) throw error;
    } catch (e) { setError(e.message); } finally { setBusy(false); }
  }

  if (session && mode !== 'reset') return <><App key={session.user.id} user={session.user} onSignOut={signOut}/>{error && <div className="auth-session-error" role="alert">{error}<button onClick={() => setError('')}>Dismiss</button></div>}</>;

  async function submit(event) {
    event.preventDefault(); setBusy(true); setError(''); setMessage('');
    try {
      let result;
      if (mode === 'reset' && session) {
        result = await supabase.auth.updateUser({ password });
        if (result.error) throw result.error;
        setPassword(''); setMode('signin'); history.replaceState(null, '', '/');
      } else if (mode === 'forgot' || mode === 'reset') {
        result = await supabase.auth.resetPasswordForEmail(email, { redirectTo: `${location.origin}/reset-password` });
        if (result.error) throw result.error;
        setMessage('If an account exists for that email, a password-reset link has been sent.');
      } else if (mode === 'signup') {
        result = await supabase.auth.signUp({ email, password, options: { emailRedirectTo: location.origin } });
        if (result.error) throw result.error;
        setMessage('Check your email to confirm your account, then sign in.'); setPassword('');
      } else {
        result = await supabase.auth.signInWithPassword({ email, password });
        if (result.error) throw result.error;
        setPassword('');
      }
    } catch (e) { setError(e.message || 'Could not complete this request. Please try again.'); }
    finally { setBusy(false); }
  }
  const changing = mode === 'reset' && session;
  const forgot = mode === 'forgot' || (mode === 'reset' && !session);
  const title = changing ? 'Choose a new password' : forgot ? 'Reset your password' : mode === 'signup' ? 'Start your next chapter' : 'Welcome back';
  function switchMode(next) { setMode(next); setError(''); setMessage(''); setPassword(''); }
  return <AuthCard><h1>{title}</h1><p>Manage your job search and pick up where you left off, on any device.</p>
    <form className="auth-form" onSubmit={submit}>
      {!changing && <label className="field"><span>Email address</span><input type="email" autoComplete="email" required value={email} onChange={e => setEmail(e.target.value)}/></label>}
      {!forgot && <label className="field"><span>{changing ? 'New password' : 'Password'}</span><input type="password" autoComplete={mode === 'signin' ? 'current-password' : 'new-password'} required minLength={mode === 'signin' ? undefined : 8} value={password} onChange={e => setPassword(e.target.value)}/></label>}
      {error && <p className="error-box" role="alert">{error}</p>}{message && <p className="auth-message" role="status">{message}</p>}
      <button className="button primary" disabled={busy}>{busy ? <LoaderCircle size={16} className="spin"/> : null}{changing ? 'Update password' : forgot ? 'Send reset link' : mode === 'signup' ? 'Create account' : 'Sign in'}</button>
    </form>
    {!changing && <div className="auth-actions"><button className="text-button" disabled={busy} onClick={() => switchMode(mode === 'signin' ? 'signup' : 'signin')}>{mode === 'signin' ? 'Create an account' : 'Back to sign in'}</button>{mode === 'signin' && <button className="text-button" disabled={busy} onClick={() => switchMode('forgot')}>Forgot password?</button>}</div>}
  </AuthCard>;
}
