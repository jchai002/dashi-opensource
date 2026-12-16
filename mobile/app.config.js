// Set an API origin and your own optional EAS project before building.
module.exports = ({ config }) => {
  const apiUrl = process.env.EXPO_PUBLIC_API_URL;
  const projectId = process.env.EAS_PROJECT_ID;

  return {
    ...config,
    plugins: [...(config.plugins || []), 'expo-video'],
    extra: {
      ...config.extra,
      apiUrl,
      ...(projectId ? { eas: { projectId } } : {}),
    },
    ...(projectId ? { updates: { url: `https://u.expo.dev/${projectId}` } } : {}),
  };
};
