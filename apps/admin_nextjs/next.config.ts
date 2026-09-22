import type { NextConfig } from 'next';

const config: NextConfig = {
  reactStrictMode: true,
  poweredByHeader: false,
  // The JavaScript compiler API is deterministic across supported CI shells;
  // the detached CLI checker can lose captured stdout in restricted runners.
  experimental: { useTypeScriptCli: false },
};

export default config;
