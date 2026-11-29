import "./env.js";
import {
  generateAuthenticationOptions,
  generateRegistrationOptions,
  verifyAuthenticationResponse,
  verifyRegistrationResponse,
} from "@simplewebauthn/server";
import type {
  AuthenticationResponseJSON,
  RegistrationResponseJSON,
} from "@simplewebauthn/server";
import { isoUint8Array } from "@simplewebauthn/server/helpers";

import { relyingParty } from "./config.js";
import { demoStore } from "./store.js";
import type { CeremonyKind, DemoStore } from "./store.js";

const supportedAlgorithmIDs = [-7, -257];

const demoSession = (credentialId: string) => ({
  credentialId,
  expiresInSeconds: 3600,
  token: "demo-session-token",
});

export interface CeremonyVerificationRequest<Response> {
  ceremonyId: string;
  response: Response;
}

export interface PasskeyDependencies {
  generateAuthenticationOptions: typeof generateAuthenticationOptions;
  generateRegistrationOptions: typeof generateRegistrationOptions;
  verifyAuthenticationResponse: typeof verifyAuthenticationResponse;
  verifyRegistrationResponse: typeof verifyRegistrationResponse;
}

const defaultDependencies: PasskeyDependencies = {
  generateAuthenticationOptions,
  generateRegistrationOptions,
  verifyAuthenticationResponse,
  verifyRegistrationResponse,
};

const withHttpsOrigin = <T extends object>(options: T) => ({
  ...options,
  origin: relyingParty.origin,
});

export const createPasskeyService = (
  store: DemoStore,
  dependencies: PasskeyDependencies = defaultDependencies
) => {
  const issueCeremonyOptions = <T extends { challenge: string }>(
    kind: CeremonyKind,
    options: T
  ) => {
    const user = store.getUser();
    const ceremonyId = store.createCeremony(
      kind,
      user.id,
      options.challenge,
      relyingParty.challengeTtlMs
    );

    return {
      ceremonyId,
      options: withHttpsOrigin(options),
    };
  };

  /**
   * Claim the ceremony before side effects so only one in-process verify can
   * write. Failed cryptographic verification releases the claim for retry.
   * Production still needs a shared durable store with atomic conditional
   * consumption across instances.
   */
  const verifyThenConsume = async <T>(
    kind: CeremonyKind,
    ceremonyId: string,
    verify: (expectedChallenge: string) => Promise<T>
  ): Promise<T> => {
    const user = store.getUser();
    const ceremony = {
      ceremonyId,
      kind,
      userId: user.id,
    };
    const expectedChallenge = store.claimCeremony(ceremony);

    try {
      const result = await verify(expectedChallenge);
      store.consumeCeremony(ceremony, expectedChallenge);
      return result;
    } catch (error) {
      store.releaseCeremony(ceremony);
      throw error;
    }
  };

  const getRegistrationOptions = async () => {
    const user = store.getUser();
    const options = await dependencies.generateRegistrationOptions({
      attestationType: "none",
      authenticatorSelection: {
        authenticatorAttachment: "platform",
        residentKey: "preferred",
        userVerification: "required",
      },
      excludeCredentials: store.getUserPasskeys().map((passkey) => ({
        id: passkey.credentialId,
        transports: passkey.transports,
      })),
      rpID: relyingParty.rpId,
      rpName: relyingParty.rpName,
      supportedAlgorithmIDs,
      timeout: 60_000,
      userDisplayName: user.displayName,
      userID: isoUint8Array.fromUTF8String(user.webAuthnUserId),
      userName: user.email,
    });

    return issueCeremonyOptions("registration", options);
  };

  const verifyRegistration = ({
    ceremonyId,
    response,
  }: CeremonyVerificationRequest<RegistrationResponseJSON>) => {
    const user = store.getUser();

    return verifyThenConsume(
      "registration",
      ceremonyId,
      async (expectedChallenge) => {
        const verification = await dependencies.verifyRegistrationResponse({
          expectedChallenge,
          expectedOrigin: [...relyingParty.expectedOrigins],
          expectedRPID: relyingParty.rpId,
          requireUserVerification: true,
          response,
          supportedAlgorithmIDs,
        });

        if (!(verification.verified && verification.registrationInfo)) {
          throw new Error("Passkey registration failed.");
        }

        const { credential, credentialBackedUp, credentialDeviceType } =
          verification.registrationInfo;

        store.savePasskey({
          backedUp: credentialBackedUp,
          counter: credential.counter,
          credentialId: credential.id,
          deviceType: credentialDeviceType,
          publicKey: credential.publicKey,
          transports: credential.transports,
          userId: user.id,
          webAuthnUserId: Buffer.from(user.webAuthnUserId, "utf-8").toString(
            "base64url"
          ),
        });

        return {
          credentialId: credential.id,
          verified: true as const,
        };
      }
    );
  };

  const getAuthenticationOptions = async () => {
    const options = await dependencies.generateAuthenticationOptions({
      rpID: relyingParty.rpId,
      timeout: 60_000,
      userVerification: "required",
    });

    return issueCeremonyOptions("authentication", options);
  };

  const verifyAuthentication = ({
    ceremonyId,
    response,
  }: CeremonyVerificationRequest<AuthenticationResponseJSON>) => {
    const passkey = store.getPasskey(response.id);

    if (!passkey) {
      throw new Error("Passkey credential was not found.");
    }

    return verifyThenConsume(
      "authentication",
      ceremonyId,
      async (expectedChallenge) => {
        const verification = await dependencies.verifyAuthenticationResponse({
          credential: {
            counter: passkey.counter,
            id: passkey.credentialId,
            publicKey: Uint8Array.from(passkey.publicKey),
            transports: passkey.transports,
          },
          expectedChallenge,
          expectedOrigin: [...relyingParty.expectedOrigins],
          expectedRPID: relyingParty.rpId,
          requireUserVerification: true,
          response,
        });

        if (!verification.verified) {
          throw new Error("Passkey authentication failed.");
        }

        store.updatePasskeyCounter(
          passkey.credentialId,
          verification.authenticationInfo.newCounter
        );

        return {
          session: demoSession(passkey.credentialId),
          verified: true as const,
        };
      }
    );
  };

  return {
    getAuthenticationOptions,
    getRegistrationOptions,
    verifyAuthentication,
    verifyRegistration,
  };
};

export const {
  getAuthenticationOptions,
  getRegistrationOptions,
  verifyAuthentication,
  verifyRegistration,
} = createPasskeyService(demoStore);
