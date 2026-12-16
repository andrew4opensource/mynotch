# mynotch website

The landing page for mynotch: Next.js (App Router), Tailwind v4, shadcn/ui, GSAP and React Bits.

```bash
pnpm install
pnpm dev      # http://localhost:3000
pnpm build
```

- `src/lib/site.ts` holds the GitHub URL and the release status.
- `src/components/notch/` is the interactive web recreation of the notch, sized from the SwiftUI sources in `../Sources/MyNotch`.
- `src/components/reactbits/` is vendored from React Bits through the shadcn registry and is excluded from linting.

Deploy on Vercel with `web` as the project's root directory.
