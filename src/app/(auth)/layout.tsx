import Image from "next/image";

export default function AuthLayout({ children }: { children: React.ReactNode }) {
  return (
    <main className="grid min-h-screen bg-white lg:grid-cols-[1fr_1fr]">
      <section className="relative hidden overflow-hidden bg-[#0B1E3D] p-12 text-white lg:flex lg:flex-col lg:justify-between">
        <Image src="/brand/logo-stacked.png" alt="Linkora Finance" width={238} height={160} className="h-24 w-auto object-contain object-left" priority />
        <div className="relative z-10 max-w-xl">
          <p className="text-xs font-semibold uppercase tracking-[.2em] text-cyan-300">Finance, in focus</p>
          <h1 className="mt-5 text-5xl font-semibold leading-tight">Clarity for every financial decision.</h1>
          <p className="mt-5 max-w-md text-blue-100/75">A secure, considered workspace for the people who keep your organization moving.</p>
        </div>
        <p className="text-xs text-blue-100/50">© 2026 Linkora Finance</p>
        <div aria-hidden="true" className="absolute -right-24 -top-20 h-96 w-96 rounded-full border border-white/10" />
        <div aria-hidden="true" className="absolute -bottom-32 right-10 h-80 w-80 rounded-full bg-cyan-500/10 blur-2xl" />
      </section>
      <section className="flex items-center justify-center px-6 py-10 sm:px-8">
        <div className="w-full max-w-[410px]">
          <div className="mb-9 flex justify-center lg:hidden">
            <Image src="/brand/logo-stacked.png" alt="Linkora Finance" width={190} height={96} className="h-16 w-auto object-contain" priority />
          </div>
          {children}
        </div>
      </section>
    </main>
  );
}
