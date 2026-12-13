'use server';

import { redirect } from 'next/navigation';
import { createSupabaseServerClient, isSupabaseConfigured } from '@/lib/supabase/server';

export type LoginState = { error?: string };

export async function signInAdmin(_prev: LoginState, formData: FormData): Promise<LoginState> {
  if (!isSupabaseConfigured()) {
    if (process.env.NODE_ENV === 'production') return { error: 'Admin authentication is not configured.' };
    redirect('/overview');
  }
  const email = String(formData.get('email') ?? '').trim();
  const password = String(formData.get('password') ?? '');
  if (!email || !password) return { error: 'Enter your email and password.' };
  const db = await createSupabaseServerClient();
  const { error } = await db.auth.signInWithPassword({ email, password });
  if (error) return { error: 'Sign-in failed. Check your credentials and MFA policy.' };
  const { data: { user } } = await db.auth.getUser();
  if (!user) return { error: 'Authentication did not create a valid session.' };
  const { data: profile } = await db.from('profiles').select('user_type,status').eq('id', user.id).single();
  if (!profile || !['ADMIN','TECHNICIAN'].includes(profile.user_type) || profile.status !== 'ACTIVE') {
    await db.auth.signOut();
    redirect('/unauthorized');
  }
  redirect(profile.user_type==='TECHNICIAN'?'/expert':'/overview');
}
