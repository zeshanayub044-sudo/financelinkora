import { createRouter, createWebHistory } from "vue-router";
import { supabase } from "./lib/vue-supabase";
import WorkspaceView from "./views/WorkspaceView.vue";
import AuthView from "./views/AuthView.vue";
export const router = createRouter({
 history: createWebHistory(import.meta.env.BASE_URL),
 routes: [
  { path: "/login", component: AuthView, meta: { public: true } },
  { path: "/signup", redirect: "/login" },
  { path: "/forgot-password", component: AuthView, meta: { public: true } },
  { path: "/reset-password", component: AuthView, meta: { public: true } },
  { path: "/set-password", component: AuthView, meta: { public: true } },
  { path: "/:pathMatch(.*)*", component: WorkspaceView }
 ],
 scrollBehavior() { return { top: 0 }; }
});

router.beforeEach(async (to) => {
 if (!supabase) return true;
 const { data: { session } } = await supabase.auth.getSession();
 if (to.meta.public) {
  if (session && !["/reset-password", "/set-password"].includes(to.path)) return "/dashboard";
  return true;
 }
 if (!session) return { path: "/login", query: { redirect: to.fullPath } };
 return true;
});
