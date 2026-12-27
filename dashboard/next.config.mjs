const nextConfig = {
  reactStrictMode: true,
  transpilePackages: ['@roomdrop/shared'],
  images: {
    remotePatterns: [
      {
        protocol: 'https',
        hostname: 'firebasestorage.googleapis.com',
      },
    ],
  },
  webpack: (config, { dev }) => {
    if (dev) {
      config.cache = false;
    }
    return config;
  },
  async redirects() {
    return [
      { source: '/sign-in', destination: '/login', permanent: false },
      { source: '/signin', destination: '/login', permanent: false },
      { source: '/sign-up', destination: '/signup', permanent: false },
      { source: '/register', destination: '/signup', permanent: false },
    ];
  },
};

export default nextConfig;
