import { describe, expect, it, jest } from "@jest/globals";
import type {
  AuthenticationResponseJSON,
  RegistrationResponseJSON,
} from "@simplewebauthn/server";

import { relyingParty } from "./config.js";
import { createPasskeyService } from "./passkeys.js";
import type { PasskeyDependencies } from "./passkeys.js";
import { createDemoStore } from "./store.js";
import type { DemoStore } from "./store.js";

const registrationResponse = (id: string) =>
  ({ id }) as RegistrationResponseJSON;

const authenticationResponse = (id: string) =>
  ({ id }) as AuthenticationResponseJSON;

const registrationVerification = (credentialId: string) => ({
  registrationInfo: {
    credential: {
      counter: 0,
      id: credentialId,
      publicKey: new Uint8Array([1, 2, 3]),
      transports: ["internal"],
    },
    credentialBackedUp: false,
    credentialDeviceType: "singleDevice",
  },
  verified: true,
});

const authenticationVerification = (newCounter = 1) => ({
  authenticationInfo: { newCounter },
  verified: true,
});

const registerExistingPasskey = (store: DemoStore, counter = 0) => {
  const { id: userId } = store.getUser();
  const kind = "registration";
  const ceremonyId = store.createCeremony(
    kind,
    userId,
    "seed-challenge",
    relyingParty.challengeTtlMs
  );
  store.completeCeremony(store.claimCeremony({ ceremonyId, kind, userId }), {
    kind,
    passkey: {
      backedUp: false,
      counter,
      credentialId: "existing-credential",
      deviceType: "singleDevice",
      publicKey: new Uint8Array([1, 2, 3]),
      transports: ["internal"],
      userId,
      webAuthnUserId: "demo-user",
    },
  });
};

const createVerificationFixture = (now?: () => number, counter = 0) => {
  const store = createDemoStore({ now });
  registerExistingPasskey(store, counter);
  const dependencies = {
    generateAuthenticationOptions: jest.fn(() =>
      Promise.resolve({ challenge: "authentication-challenge" })
    ),
    generateRegistrationOptions: jest.fn(() =>
      Promise.resolve({ challenge: "registration-challenge" })
    ),
    verifyAuthenticationResponse: jest.fn(() =>
      Promise.resolve(authenticationVerification())
    ),
    verifyRegistrationResponse: jest.fn(() =>
      Promise.resolve(registrationVerification("new-credential"))
    ),
  };

  return {
    dependencies,
    service: createPasskeyService(store, dependencies as never),
    store,
  };
};

describe("passkey ceremony service", () => {
  it.each([
    ["registration then authentication", ["registration", "authentication"]],
    ["authentication then registration", ["authentication", "registration"]],
  ] as const)(
    "completes overlapping ceremonies: %s",
    async (_case, completionOrder) => {
      const ceremonyIds = ["seed-id", "registration-id", "authentication-id"];
      const store = createDemoStore({
        createCeremonyId: () => ceremonyIds.shift() ?? "unexpected-id",
      });
      registerExistingPasskey(store);
      const dependencies = {
        generateAuthenticationOptions: jest.fn(
          (
            _options: Parameters<
              PasskeyDependencies["generateAuthenticationOptions"]
            >[0]
          ) =>
            Promise.resolve({
              challenge: "authentication-challenge",
            })
        ),
        generateRegistrationOptions: jest.fn(
          (
            _options: Parameters<
              PasskeyDependencies["generateRegistrationOptions"]
            >[0]
          ) =>
            Promise.resolve({
              challenge: "registration-challenge",
            })
        ),
        verifyAuthenticationResponse: jest.fn(
          (
            _options: Parameters<
              PasskeyDependencies["verifyAuthenticationResponse"]
            >[0]
          ) => Promise.resolve(authenticationVerification())
        ),
        verifyRegistrationResponse: jest.fn(
          (
            _options: Parameters<
              PasskeyDependencies["verifyRegistrationResponse"]
            >[0]
          ) => Promise.resolve(registrationVerification("new-credential"))
        ),
      };
      const service = createPasskeyService(store, dependencies as never);
      const registration = await service.getRegistrationOptions();
      const authentication = await service.getAuthenticationOptions();

      const completions = {
        authentication: () =>
          service.verifyAuthentication({
            ceremonyId: authentication.ceremonyId,
            response: authenticationResponse("existing-credential"),
          }),
        registration: () =>
          service.verifyRegistration({
            ceremonyId: registration.ceremonyId,
            response: registrationResponse("new-credential"),
          }),
      };

      await expect(completions[completionOrder[0]]()).resolves.toMatchObject({
        verified: true,
      });
      await expect(completions[completionOrder[1]]()).resolves.toMatchObject({
        verified: true,
      });

      const supportedAlgorithmIDs = [-7, -257];
      expect(dependencies.generateRegistrationOptions).toHaveBeenCalledWith(
        expect.objectContaining({
          authenticatorSelection: {
            authenticatorAttachment: "platform",
            residentKey: "preferred",
            userVerification: "required",
          },
          supportedAlgorithmIDs,
        })
      );
      expect(dependencies.generateAuthenticationOptions).toHaveBeenCalledWith(
        expect.objectContaining({ userVerification: "required" })
      );
      expect(
        dependencies.verifyRegistrationResponse.mock.calls[0]?.[0]
      ).toEqual(
        expect.objectContaining({
          expectedChallenge: "registration-challenge",
          expectedOrigin: relyingParty.expectedOrigins,
          requireUserVerification: true,
          supportedAlgorithmIDs,
        })
      );
      expect(
        dependencies.verifyAuthenticationResponse.mock.calls[0]?.[0]
      ).toEqual(
        expect.objectContaining({
          expectedChallenge: "authentication-challenge",
          expectedOrigin: relyingParty.expectedOrigins,
          requireUserVerification: true,
        })
      );
    }
  );

  it("leaves ceremonies available when a different client's response fails", async () => {
    const ceremonyIds = ["first-id", "second-id"];
    const store = createDemoStore({
      createCeremonyId: () => ceremonyIds.shift() ?? "unexpected-id",
    });
    const responseChallenges = new Map([
      ["first-client", "first-challenge"],
      ["second-client", "second-challenge"],
    ]);
    const dependencies = {
      generateAuthenticationOptions: jest.fn(),
      generateRegistrationOptions: jest
        .fn()
        .mockResolvedValueOnce({ challenge: "first-challenge" } as never)
        .mockResolvedValueOnce({ challenge: "second-challenge" } as never),
      verifyAuthenticationResponse: jest.fn(),
      verifyRegistrationResponse: jest.fn(
        ({
          expectedChallenge,
          response,
        }: {
          expectedChallenge: string;
          response: RegistrationResponseJSON;
        }) => {
          const responseId = response.id;
          if (responseChallenges.get(responseId) !== expectedChallenge) {
            throw new Error("Passkey response challenge did not match.");
          }
          return Promise.resolve(registrationVerification(responseId));
        }
      ),
    };
    const service = createPasskeyService(store, dependencies as never);
    const first = await service.getRegistrationOptions();
    const second = await service.getRegistrationOptions();

    await expect(
      service.verifyRegistration({
        ceremonyId: second.ceremonyId,
        response: registrationResponse("first-client"),
      })
    ).rejects.toThrow("Passkey response challenge did not match.");

    await expect(
      service.verifyRegistration({
        ceremonyId: first.ceremonyId,
        response: registrationResponse("first-client"),
      })
    ).resolves.toMatchObject({ verified: true });
    await expect(
      service.verifyRegistration({
        ceremonyId: second.ceremonyId,
        response: registrationResponse("second-client"),
      })
    ).resolves.toMatchObject({ verified: true });
  });

  it("allows only one concurrent verification to consume a ceremony", async () => {
    const store = createDemoStore({
      createCeremonyId: () => "registration-id",
    });
    const dependencies = {
      generateAuthenticationOptions: jest.fn(),
      generateRegistrationOptions: jest.fn(() =>
        Promise.resolve({
          challenge: "registration-challenge",
        })
      ),
      verifyAuthenticationResponse: jest.fn(),
      verifyRegistrationResponse: jest.fn(() =>
        Promise.resolve(registrationVerification("new-credential"))
      ),
    };
    const service = createPasskeyService(store, dependencies as never);
    const registration = await service.getRegistrationOptions();
    const request = {
      ceremonyId: registration.ceremonyId,
      response: registrationResponse("new-credential"),
    };

    const results = await Promise.allSettled([
      service.verifyRegistration(request),
      service.verifyRegistration(request),
    ]);

    expect(results.filter(({ status }) => status === "fulfilled")).toHaveLength(
      1
    );
    expect(results.filter(({ status }) => status === "rejected")).toHaveLength(
      1
    );
    expect(store.getUserPasskeys()).toHaveLength(1);
    expect(store.getPasskey("new-credential")).toMatchObject({
      credentialId: "new-credential",
    });
  });

  it("updates the sign counter at most once for concurrent authentication verifies", async () => {
    const store = createDemoStore();
    registerExistingPasskey(store);
    const dependencies = {
      generateAuthenticationOptions: jest.fn(() =>
        Promise.resolve({
          challenge: "authentication-challenge",
        })
      ),
      generateRegistrationOptions: jest.fn(),
      verifyAuthenticationResponse: jest.fn(() =>
        Promise.resolve(authenticationVerification())
      ),
      verifyRegistrationResponse: jest.fn(),
    };
    const service = createPasskeyService(store, dependencies as never);
    const authentication = await service.getAuthenticationOptions();
    const request = {
      ceremonyId: authentication.ceremonyId,
      response: authenticationResponse("existing-credential"),
    };

    const results = await Promise.allSettled([
      service.verifyAuthentication(request),
      service.verifyAuthentication(request),
    ]);

    expect(results.filter(({ status }) => status === "fulfilled")).toHaveLength(
      1
    );
    expect(results.filter(({ status }) => status === "rejected")).toHaveLength(
      1
    );
    expect(store.getPasskey("existing-credential")?.counter).toBe(1);
    const fulfilled = results.find((result) => result.status === "fulfilled");
    expect(fulfilled).toMatchObject({
      value: {
        session: {
          credentialId: "existing-credential",
          token: "demo-session-token",
        },
        verified: true,
      },
    });
  });
});

describe("verified credential updates", () => {
  it("leaves the credential list unchanged when registration expires during verification", async () => {
    let currentTime = 1000;
    const { dependencies, service, store } = createVerificationFixture(
      () => currentTime
    );
    const verification =
      Promise.withResolvers<ReturnType<typeof registrationVerification>>();
    dependencies.verifyRegistrationResponse.mockReturnValueOnce(
      verification.promise
    );
    const { ceremonyId } = await service.getRegistrationOptions();
    const pending = service.verifyRegistration({
      ceremonyId,
      response: registrationResponse("new-credential"),
    });
    expect(dependencies.verifyRegistrationResponse).toHaveBeenCalledTimes(1);

    currentTime += relyingParty.challengeTtlMs;
    verification.resolve(registrationVerification("new-credential"));

    await expect(pending).rejects.toThrow("The passkey ceremony expired.");
    expect(store.getPasskey("new-credential")).toBeUndefined();
  });

  it("leaves the sign counter unchanged when authentication expires during verification", async () => {
    let currentTime = 1000;
    const { dependencies, service, store } = createVerificationFixture(
      () => currentTime
    );
    const verification =
      Promise.withResolvers<ReturnType<typeof authenticationVerification>>();
    dependencies.verifyAuthenticationResponse.mockReturnValueOnce(
      verification.promise
    );
    const { ceremonyId } = await service.getAuthenticationOptions();
    const pending = service.verifyAuthentication({
      ceremonyId,
      response: authenticationResponse("existing-credential"),
    });
    expect(dependencies.verifyAuthenticationResponse).toHaveBeenCalledTimes(1);

    currentTime += relyingParty.challengeTtlMs;
    verification.resolve(authenticationVerification());

    await expect(pending).rejects.toThrow("The passkey ceremony expired.");
    expect(store.getPasskey("existing-credential")?.counter).toBe(0);
  });

  it.each([0, 1, 2])(
    "rejects counter %i when another ceremony already committed counter 2",
    async (staleCounter) => {
      const { dependencies, service, store } = createVerificationFixture();
      const firstVerification =
        Promise.withResolvers<ReturnType<typeof authenticationVerification>>();
      dependencies.generateAuthenticationOptions
        .mockResolvedValueOnce({ challenge: "first-challenge" })
        .mockResolvedValueOnce({ challenge: "second-challenge" });
      dependencies.verifyAuthenticationResponse
        .mockReturnValueOnce(firstVerification.promise)
        .mockResolvedValueOnce(authenticationVerification(2));
      const first = await service.getAuthenticationOptions();
      const second = await service.getAuthenticationOptions();
      const response = authenticationResponse("existing-credential");

      const pending = service.verifyAuthentication({
        ceremonyId: first.ceremonyId,
        response,
      });
      await expect(
        service.verifyAuthentication({
          ceremonyId: second.ceremonyId,
          response,
        })
      ).resolves.toMatchObject({ verified: true });
      firstVerification.resolve(authenticationVerification(staleCounter));

      await expect(pending).rejects.toThrow(
        `Response counter value ${staleCounter} was lower than expected 2`
      );
      expect(store.getPasskey("existing-credential")?.counter).toBe(2);
    }
  );

  it("allows both overlapping authentications when all sign counters are zero", async () => {
    const { dependencies, service, store } = createVerificationFixture();
    dependencies.generateAuthenticationOptions
      .mockResolvedValueOnce({ challenge: "first-challenge" })
      .mockResolvedValueOnce({ challenge: "second-challenge" });
    dependencies.verifyAuthenticationResponse.mockResolvedValue(
      authenticationVerification(0)
    );
    const first = await service.getAuthenticationOptions();
    const second = await service.getAuthenticationOptions();
    const response = authenticationResponse("existing-credential");

    const results = await Promise.all([
      service.verifyAuthentication({ ceremonyId: first.ceremonyId, response }),
      service.verifyAuthentication({ ceremonyId: second.ceremonyId, response }),
    ]);

    const expectedResult = {
      session: {
        credentialId: "existing-credential",
        expiresInSeconds: 3600,
        token: "demo-session-token",
      },
      verified: true,
    };
    expect(results).toEqual([expectedResult, expectedResult]);
    expect(store.getPasskey("existing-credential")?.counter).toBe(0);
  });

  it("preserves an existing credential when registration returns the same ID", async () => {
    const { dependencies, service, store } = createVerificationFixture(
      undefined,
      4
    );
    dependencies.verifyRegistrationResponse.mockResolvedValueOnce(
      registrationVerification("existing-credential")
    );
    const existingPasskey = store.getPasskey("existing-credential");
    const { ceremonyId } = await service.getRegistrationOptions();

    await expect(
      service.verifyRegistration({
        ceremonyId,
        response: registrationResponse("existing-credential"),
      })
    ).rejects.toThrow("Passkey registration failed.");
    expect(store.getPasskey("existing-credential")).toBe(existingPasskey);
  });
});
