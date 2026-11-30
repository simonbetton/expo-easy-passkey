import { randomUUID } from "node:crypto";

import type {
  Base64URLString,
  CredentialDeviceType,
  WebAuthnCredential,
} from "@simplewebauthn/server";

export interface DemoUser {
  displayName: string;
  email: string;
  id: string;
  webAuthnUserId: string;
}

export type CeremonyKind = "authentication" | "registration";

export interface CeremonyRef {
  ceremonyId: string;
  kind: CeremonyKind;
  userId: string;
}

export type CeremonyStatus = "pending" | "processing";

export interface StoredCeremony {
  challenge: string;
  ceremonyId: string;
  expiresAt: number;
  kind: CeremonyKind;
  status: CeremonyStatus;
  userId: string;
}

export interface StoredPasskey {
  backedUp: boolean;
  counter: number;
  credentialId: Base64URLString;
  deviceType: CredentialDeviceType;
  publicKey: Uint8Array;
  transports?: WebAuthnCredential["transports"];
  userId: string;
  webAuthnUserId: Base64URLString;
}

type CeremonyClaim = Readonly<StoredCeremony>;

export type CredentialChange =
  | { kind: "registration"; passkey: StoredPasskey }
  | { kind: "authentication"; credentialId: string; counter: number };

const demoUser: DemoUser = {
  displayName: "Demo User",
  email: "demo@expo-easy-passkey-example-backend.vercel.app",
  id: "demo-user",
  webAuthnUserId: "expo-easy-passkey-demo-user",
};

interface DemoStoreOptions {
  createCeremonyId?: () => string;
  now?: () => number;
}

export const createDemoStore = ({
  createCeremonyId = randomUUID,
  now = Date.now,
}: DemoStoreOptions = {}) => {
  const ceremonies = new Map<string, StoredCeremony>();
  const passkeys = new Map<Base64URLString, StoredPasskey>();

  const purgeExpiredCeremonies = (currentTime: number): void => {
    for (const [ceremonyId, ceremony] of ceremonies) {
      if (ceremony.expiresAt <= currentTime) {
        ceremonies.delete(ceremonyId);
      }
    }
  };

  const getCeremony = ({
    ceremonyId,
    kind,
    userId,
  }: CeremonyRef): StoredCeremony => {
    const ceremony = ceremonies.get(ceremonyId);

    if (!ceremony) {
      throw new Error("No matching passkey ceremony is pending.");
    }

    if (ceremony.kind !== kind || ceremony.userId !== userId) {
      throw new Error("The passkey ceremony does not match this request.");
    }

    const currentTime = now();
    if (ceremony.expiresAt <= currentTime) {
      ceremonies.delete(ceremonyId);
      throw new Error("The passkey ceremony expired.");
    }

    purgeExpiredCeremonies(currentTime);
    return ceremony;
  };

  const getUserPasskeys = (userId: string): StoredPasskey[] =>
    [...passkeys.values()].filter((passkey) => passkey.userId === userId);

  return {
    /**
     * Atomically move a pending ceremony to processing. Only one claim can
     * succeed per ceremony ID. Failed verification should `releaseCeremony`
     * so a later retry can claim again.
     */
    claimCeremony(ceremony: CeremonyRef): CeremonyClaim {
      const storedCeremony = getCeremony(ceremony);

      if (storedCeremony.status !== "pending") {
        throw new Error("No matching passkey ceremony is pending.");
      }

      const claim: CeremonyClaim = Object.freeze({
        ...storedCeremony,
        status: "processing",
      });
      ceremonies.set(ceremony.ceremonyId, claim);

      return claim;
    },

    /** Apply a verified credential change and consume its claim in one step. */
    completeCeremony(claim: CeremonyClaim, change: CredentialChange): void {
      const storedCeremony = getCeremony(claim);

      if (storedCeremony.challenge !== claim.challenge) {
        throw new Error("The passkey ceremony challenge does not match.");
      }
      // A verification may finish only the claim it acquired.
      if (storedCeremony !== claim || storedCeremony.status !== "processing") {
        throw new Error("No matching passkey ceremony is pending.");
      }
      if (change.kind !== claim.kind) {
        throw new Error("The passkey ceremony does not match this request.");
      }

      if (change.kind === "registration") {
        const { passkey } = change;
        if (
          passkey.userId !== claim.userId ||
          passkeys.has(passkey.credentialId)
        ) {
          throw new Error("Passkey registration failed.");
        }
        passkeys.set(passkey.credentialId, passkey);
      } else {
        const { credentialId, counter } = change;
        const passkey = passkeys.get(credentialId);
        if (passkey?.userId !== claim.userId) {
          throw new Error("Passkey credential was not found.");
        }

        // Match the verifier's rule against the latest stored counter.
        if (
          counter <= passkey.counter &&
          (counter !== 0 || passkey.counter !== 0)
        ) {
          throw new Error(
            `Response counter value ${counter} was lower than expected ${passkey.counter}`
          );
        }
        passkeys.set(credentialId, { ...passkey, counter });
      }

      ceremonies.delete(claim.ceremonyId);
    },

    createCeremony(
      kind: CeremonyKind,
      userId: string,
      challenge: string,
      ttlMs: number
    ): string {
      const currentTime = now();
      purgeExpiredCeremonies(currentTime);

      const ceremonyId = createCeremonyId();
      if (ceremonies.has(ceremonyId)) {
        throw new Error("The passkey ceremony identifier was not unique.");
      }

      ceremonies.set(ceremonyId, {
        ceremonyId,
        challenge,
        expiresAt: currentTime + ttlMs,
        kind,
        status: "pending",
        userId,
      });

      return ceremonyId;
    },

    getCeremonyChallenge(ceremony: CeremonyRef): string {
      return getCeremony(ceremony).challenge;
    },

    getPasskey(credentialId: string): StoredPasskey | undefined {
      return passkeys.get(credentialId);
    },

    getUser(): DemoUser {
      return demoUser;
    },

    getUserPasskeys(): StoredPasskey[] {
      return getUserPasskeys(demoUser.id);
    },

    releaseCeremony(claim: CeremonyClaim): void {
      if (ceremonies.get(claim.ceremonyId) !== claim) {
        return;
      }

      ceremonies.set(claim.ceremonyId, {
        ...claim,
        status: "pending",
      });
    },
  };
};

export type DemoStore = ReturnType<typeof createDemoStore>;

export const demoStore = createDemoStore();
