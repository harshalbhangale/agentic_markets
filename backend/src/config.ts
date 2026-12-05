function required(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`Missing required env var ${name}`);
  return value;
}

export const config = {
  port: Number(process.env.PORT ?? 8080),
  databaseUrl: required("DATABASE_URL"),
  privyAppId: required("PRIVY_APP_ID"),
  anthropicApiKey: process.env.ANTHROPIC_API_KEY ?? "",
  awsRegion: process.env.AWS_REGION ?? "ap-south-1",
  s3Bucket: process.env.S3_BUCKET ?? "airshot-screenshots",
};
