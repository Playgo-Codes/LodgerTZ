// Install @supabase/supabase-js in your React project and pin its version.
import { createClient } from '@supabase/supabase-js';
export const supabase = createClient(import.meta.env.VITE_SUPABASE_URL, import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY);
export async function login(email,password){const {data,error}=await supabase.auth.signInWithPassword({email,password});if(error)throw error;const result=await supabase.from('profiles').select('role,lodge_id,region,council,ward').eq('user_id',data.user.id).single();if(result.error){await supabase.auth.signOut();throw result.error;}return result.data;}
export async function rpc(name,args){const {data,error}=await supabase.rpc(name,args);if(error)throw error;return data;}
export const checkIn = args => rpc('check_in',args);
export const recordPayment = args => rpc('record_payment',args);
export const checkout = id => rpc('check_out',{p_stay:id});
export const dashboard = (from,to) => rpc('dashboard',{p_from:from,p_to:to});
