const env = import.meta.env;

export const config = {
  apiUrl: (env.VITE_API_URL ?? "").replace(/\/+$/, ""),
  tenantId: env.VITE_ENTRA_TENANT_ID ?? "",
  clientId: env.VITE_ENTRA_CLIENT_ID ?? "",
  gaMeasurementId: env.VITE_GA_MEASUREMENT_ID ?? "",
  // Mock mode: no backend and no Entra sign-in. Used until the API is deployed.
  useMock: env.VITE_USE_MOCK === "true" || !env.VITE_API_URL,
};

export const apiScope = `api://${config.clientId}/access_as_user`;

export const MAX_UPLOAD_BYTES = 10 * 1024 * 1024; // contract: at most 10 MB
