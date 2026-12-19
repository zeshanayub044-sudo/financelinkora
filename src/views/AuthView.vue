<script setup lang="ts">
import { computed, ref } from "vue";
import { useRoute, useRouter } from "vue-router";
import { supabase, configurationError } from "../lib/vue-supabase";
const route = useRoute(); const router = useRouter();
const email = ref(""); const password = ref(""); const busy = ref(false); const message = ref(""); const error = ref("");
const mode = computed(() => String(route.path).replace("/", ""));
const titles: Record<string,string> = { login:"Welcome back", signup:"Create your account", "forgot-password":"Reset your password", "reset-password":"Choose a new password" };
const title = computed(() => titles[mode.value] || "Welcome back");
async function submit() {
 if (!supabase) { error.value = configurationError() || "Supabase is unavailable."; return; }
 busy.value = true; error.value = ""; message.value = "";
 try {
  if (mode.value === "login") {
   const result = await supabase.auth.signInWithPassword({email:email.value,password:password.value});
   if (result.error) throw result.error;
   const requested = typeof route.query.redirect === "string" ? route.query.redirect : "";
   const destination = requested.startsWith("/") && !requested.startsWith("//") ? requested : "/dashboard";
   await router.push(destination);
  } else if (mode.value === "signup") {
   const result = await supabase.auth.signUp({email:email.value,password:password.value,options:{emailRedirectTo:location.origin+"/login"}});
   if (result.error) throw result.error;
   message.value = result.data.session ? "Account created. Opening workspace…" : "Account request received. Check your email to confirm the address.";
   if (result.data.session) await router.push("/dashboard");
  } else if (mode.value === "forgot-password") {
   const result = await supabase.auth.resetPasswordForEmail(email.value,{redirectTo:location.origin+"/reset-password"});
   if (result.error) throw result.error; message.value = "If this email belongs to an account, a reset link has been sent.";
  } else {
   const result = await supabase.auth.updateUser({password:password.value});
   if (result.error) throw result.error; message.value = "Password updated. You can now sign in.";
  }
 } catch(e) { error.value = e instanceof Error ? e.message : "Authentication failed. Please try again."; }
 finally { busy.value = false; }
}
</script>
<template>
 <main class="auth-page"><section class="auth-card">
  <div class="brand-mark">L</div><p class="eyebrow">LINKORA SOLUTION</p><h1>{{ title }}</h1>
  <p class="muted">Secure financial management for your organization.</p>
  <form class="stack" @submit.prevent="submit">
   <label v-if="mode !== 'reset-password'">Work email<input v-model.trim="email" type="email" autocomplete="email" required /></label>
   <label v-if="mode !== 'forgot-password'">Password<input v-model="password" type="password" :autocomplete="mode === 'login' ? 'current-password' : 'new-password'" minlength="8" required /></label>
   <button class="primary full" :disabled="busy">{{ busy ? "Please wait…" : title }}</button>
  </form>
  <p v-if="error" class="error" role="alert">{{ error }}</p><p v-if="message" class="success" role="status">{{ message }}</p>
  <nav class="auth-links"><RouterLink v-if="mode !== 'login'" to="/login">Sign in</RouterLink><RouterLink v-if="mode === 'login'" to="/signup">Create account</RouterLink><RouterLink v-if="mode === 'login'" to="/forgot-password">Forgot password?</RouterLink></nav>
 </section></main>
</template>
