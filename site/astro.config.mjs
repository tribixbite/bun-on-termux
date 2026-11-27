// @ts-check
import { defineConfig } from 'astro/config';
import svelte from '@astrojs/svelte';
import tailwindcss from '@tailwindcss/vite';

export default defineConfig({
  site: 'https://bun.termux.party',
  // Astro 7 defaults to 'jsx', which strips whitespace between inline elements
  // ("79/80 tests pass <span>v1.3.10</span>" → "tests passv1.3.10"). The page
  // relies on that whitespace, so keep the Astro 6 behaviour.
  compressHTML: true,
  integrations: [svelte()],
  vite: {
    plugins: [tailwindcss()],
  },
});
