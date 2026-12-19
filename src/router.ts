import { createRouter, createWebHistory } from "vue-router";
import { supabase } from "./lib/vue-supabase";
import WorkspaceView from "./views/WorkspaceView.vue";
import AuthView from "./views/AuthView.vue";
export const router = createRouter({
 history: createWebHistory(import.meta.env.BASE_URL),
 routes: [
  { path: "/login", component: AuthView, meta: { public: true } },
  { path: "/signup", component: AuthView, meta: { public: true } },
  { path: "/forgot-password", component: AuthView, meta: { public: true } },
  { path: "/reset-password", component: AuthView, meta: { public: true } },
  { path: "/:pathMatch(.*)*", component: WorkspaceView }
 ],
 scrollBehavior() { return { top: 0 }; }
});
