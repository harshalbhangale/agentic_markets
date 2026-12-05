import { GetObjectCommand, PutObjectCommand, S3Client } from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";
import { config } from "./config.js";

const s3 = new S3Client({ region: config.awsRegion });

export function uploadUrl(key: string): Promise<string> {
  return getSignedUrl(s3, new PutObjectCommand({ Bucket: config.s3Bucket, Key: key, ContentType: "image/jpeg" }), { expiresIn: 900 });
}

export function downloadUrl(key: string): Promise<string> {
  return getSignedUrl(s3, new GetObjectCommand({ Bucket: config.s3Bucket, Key: key }), { expiresIn: 900 });
}

export async function fetchImageBase64(key: string): Promise<string> {
  const res = await fetch(await downloadUrl(key));
  if (!res.ok) throw new Error(`Image download failed: HTTP ${res.status}`);
  return Buffer.from(await res.arrayBuffer()).toString("base64");
}
