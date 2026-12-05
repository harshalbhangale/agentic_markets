import type { NextFunction, Request, Response } from "express";
import { createRemoteJWKSet, jwtVerify } from "jose";
import { config } from "./config.js";

// Privy access tokens are ES256 JWTs. Verify them against Privy's public JWKS.
const jwks = createRemoteJWKSet(
  new URL(`https://auth.privy.io/api/v1/apps/${config.privyAppId}/jwks.json`)
);

export interface AuthedRequest extends Request {
  userId?: string;
}

export async function requireUser(req: AuthedRequest, res: Response, next: NextFunction) {
  const header = req.headers.authorization ?? "";
  const token = header.startsWith("Bearer ") ? header.slice(7) : "";
  if (!token) {
    res.status(401).json({ error: "Missing bearer token" });
    return;
  }
  try {
    const { payload } = await jwtVerify(token, jwks, {
      issuer: "privy.io",
      audience: config.privyAppId,
    });
    if (!payload.sub) throw new Error("token has no subject");
    req.userId = payload.sub;
    next();
  } catch {
    res.status(401).json({ error: "Invalid or expired token" });
  }
}
