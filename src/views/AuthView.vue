<script setup lang="ts">
import { computed, ref } from "vue";
import { useRoute, useRouter } from "vue-router";
import { supabase, configurationError } from "../lib/vue-supabase";
const route = useRoute(); const router = useRouter();
const email = ref(""); const password = ref(""); const confirmPassword = ref("");
const busy = ref(false); const message = ref(""); const error = ref("");
const mode = computed(() => String(route.path).replace("/", ""));
const titles: Record<string,string> = {
 login:"Welcome back",
 "forgot-password":"Reset your password",
 "reset-password":"Choose a new password",
 "set-password":"Set your password"
};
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
  } else if (mode.value === "forgot-password") {
   const result = await supabase.auth.resetPasswordForEmail(email.value,{redirectTo:location.origin+"/reset-password"});
   if (result.error) throw result.error; message.value = "If this email belongs to an account, a reset link has been sent.";
  } else {
   if (password.value.length < 8) throw new Error("Password must be at least 8 characters.");
   if (password.value !== confirmPassword.value) throw new Error("Passwords do not match.");
   const { data: { session } } = await supabase.auth.getSession();
   if (!session) throw new Error("This invitation link is invalid or has expired. Ask your administrator to send a new invitation.");
   const result = await supabase.auth.updateUser({password:password.value});
   if (result.error) throw result.error;
   message.value = "Password created successfully. Opening your workspace…";
   await router.push("/dashboard");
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
   <label v-if="mode === 'login' || mode === 'forgot-password'">Work email<input v-model.trim="email" type="email" autocomplete="email" required /></label>
   <label v-if="mode !== 'forgot-password'">Password<input v-model="password" type="password" :autocomplete="mode === 'login' ? 'current-password' : 'new-password'" minlength="8" required /></label>
   <label v-if="mode === 'set-password' || mode === 'reset-password'">Confirm password<input v-model="confirmPassword" type="password" autocomplete="new-password" minlength="8" required /></label>
   <button class="primary full" :disabled="busy">{{ busy ? "Please wait…" : title }}</button>
  </form>
  <p v-if="error" class="error" role="alert">{{ error }}</p><p v-if="message" class="success" role="status">{{ message }}</p>
  <nav class="auth-links"><RouterLink v-if="mode !== 'login'" to="/login">Sign in</RouterLink><RouterLink v-if="mode === 'login'" to="/forgot-password">Forgot password?</RouterLink></nav>
 </section></main>
</template>
