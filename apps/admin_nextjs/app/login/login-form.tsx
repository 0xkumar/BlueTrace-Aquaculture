'use client';
import { useActionState } from 'react';
import { signInAdmin, type LoginState } from './actions';

const initialState: LoginState = {};
export function LoginForm(){
  const [state, action, pending] = useActionState(signInAdmin, initialState);
  return <form className="login-card" action={action}>
    <h2>Admin sign in</h2>
    <p>Use your platform-admin account. Privileged roles are verified against the database after authentication.</p>
    <label>Email<input name="email" type="email" placeholder="admin@company.com" autoComplete="email" required disabled={pending}/></label>
    <label>Password<input name="password" type="password" autoComplete="current-password" required disabled={pending}/></label>
    {state.error && <div className="form-error" role="alert">{state.error}</div>}
    <button className="button button-primary" type="submit" disabled={pending}>{pending?'Signing in…':'Continue securely'}</button>
  </form>;
}
