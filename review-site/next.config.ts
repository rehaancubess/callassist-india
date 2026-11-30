import type { NextConfig } from 'next';

// Exported as static files for Firebase Hosting (callassistindia.com). The
// root firebase.json serves the output; keep every page free of server-only
// features so the export keeps working.
const nextConfig: NextConfig = {
  output: 'export',
};

export default nextConfig;
