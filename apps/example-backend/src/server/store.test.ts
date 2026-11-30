import { describe, expect, it } from "@jest/globals";

import { createDemoStore } from "./store.js";
import type { CeremonyKind } from "./store.js";

const ceremonyRef = (
  kind: CeremonyKind,
  ceremonyId: string,
  userId = "demo-user"
) => ({ ceremonyId, kind, userId });

const registration = (credentialId = "new-credential") => ({
  kind: "registration" as const,
  passkey: {
    backedUp: false,
    counter: 0,
    credentialId,
    deviceType: "singleDevice" as const,
    publicKey: new Uint8Array([1, 2, 3]),
    userId: "demo-user",
    webAuthnUserId: "demo-user",
  },
});

describe("demo ceremony store", () => {
  it("keeps overlapping ceremonies distinct and consumes them in either order", () => {
    const ceremonyIds = ["seed-id", "registration-id", "authentication-id"];
    const store = createDemoStore({
      createCeremonyId: () => ceremonyIds.shift() ?? "unexpected-id",
      now: () => 1000,
    });

    const seedId = store.createCeremony(
      "registration",
      "demo-user",
      "seed-challenge",
      60_000
    );
    store.completeCeremony(
      store.claimCeremony(ceremonyRef("registration", seedId)),
      registration("existing-credential")
    );

    const registrationId = store.createCeremony(
      "registration",
      "demo-user",
      "registration-challenge",
      60_000
    );
    const authenticationId = store.createCeremony(
      "authentication",
      "demo-user",
      "authentication-challenge",
      60_000
    );

    expect(authenticationId).not.toBe(registrationId);
    expect(
      store.getCeremonyChallenge(
        ceremonyRef("authentication", authenticationId)
      )
    ).toBe("authentication-challenge");
    store.completeCeremony(
      store.claimCeremony(ceremonyRef("authentication", authenticationId)),
      {
        counter: 1,
        credentialId: "existing-credential",
        kind: "authentication",
      }
    );
    expect(
      store.getCeremonyChallenge(ceremonyRef("registration", registrationId))
    ).toBe("registration-challenge");
    store.completeCeremony(
      store.claimCeremony(ceremonyRef("registration", registrationId)),
      registration()
    );

    expect(() =>
      store.getCeremonyChallenge(
        ceremonyRef("authentication", authenticationId)
      )
    ).toThrow("No matching passkey ceremony is pending.");
    expect(() =>
      store.getCeremonyChallenge(ceremonyRef("registration", registrationId))
    ).toThrow("No matching passkey ceremony is pending.");
  });

  it("does not consume a ceremony for the wrong kind, user, or challenge", () => {
    const store = createDemoStore({
      createCeremonyId: () => "registration-id",
      now: () => 1000,
    });
    const ceremonyId = store.createCeremony(
      "registration",
      "demo-user",
      "registration-challenge",
      60_000
    );
    const claim = store.claimCeremony(ceremonyRef("registration", ceremonyId));

    expect(() =>
      store.completeCeremony(
        { ...claim, kind: "authentication" },
        registration()
      )
    ).toThrow("The passkey ceremony does not match this request.");
    expect(() =>
      store.completeCeremony(
        { ...claim, userId: "another-user" },
        registration()
      )
    ).toThrow("The passkey ceremony does not match this request.");
    expect(() =>
      store.completeCeremony(
        { ...claim, challenge: "another-challenge" },
        registration()
      )
    ).toThrow("The passkey ceremony challenge does not match.");

    expect(
      store.getCeremonyChallenge(ceremonyRef("registration", ceremonyId))
    ).toBe("registration-challenge");
    expect(store.getUserPasskeys()).toHaveLength(0);
  });

  it("rejects replay without disturbing another ceremony", () => {
    const ceremonyIds = ["first-id", "second-id"];
    const store = createDemoStore({
      createCeremonyId: () => ceremonyIds.shift() ?? "unexpected-id",
      now: () => 1000,
    });
    const firstId = store.createCeremony(
      "registration",
      "demo-user",
      "first-challenge",
      60_000
    );
    const secondId = store.createCeremony(
      "registration",
      "demo-user",
      "second-challenge",
      60_000
    );

    const claim = store.claimCeremony(ceremonyRef("registration", firstId));
    store.completeCeremony(claim, registration());

    expect(() =>
      store.completeCeremony(claim, registration("replayed-credential"))
    ).toThrow("No matching passkey ceremony is pending.");
    expect(
      store.getCeremonyChallenge(ceremonyRef("registration", secondId))
    ).toBe("second-challenge");
    expect(store.getPasskey("replayed-credential")).toBeUndefined();
  });

  it("removes expired ceremonies while retaining unexpired records", () => {
    let currentTime = 1000;
    const ceremonyIds = ["expired-id", "active-id", "new-id"];
    const store = createDemoStore({
      createCeremonyId: () => ceremonyIds.shift() ?? "unexpected-id",
      now: () => currentTime,
    });
    const expiredId = store.createCeremony(
      "registration",
      "demo-user",
      "expired-challenge",
      10
    );
    const activeId = store.createCeremony(
      "authentication",
      "demo-user",
      "active-challenge",
      60_000
    );

    currentTime = 1011;
    store.createCeremony("registration", "demo-user", "new-challenge", 60_000);

    expect(() =>
      store.getCeremonyChallenge(ceremonyRef("registration", expiredId))
    ).toThrow("No matching passkey ceremony is pending.");
    expect(
      store.getCeremonyChallenge(ceremonyRef("authentication", activeId))
    ).toBe("active-challenge");
  });

  it("allows only one claim per pending ceremony and restores the claim after release", () => {
    const store = createDemoStore({
      createCeremonyId: () => "registration-id",
      now: () => 1000,
    });
    const ceremonyId = store.createCeremony(
      "registration",
      "demo-user",
      "registration-challenge",
      60_000
    );
    const ceremony = ceremonyRef("registration", ceremonyId);

    const firstClaim = store.claimCeremony(ceremony);
    expect(firstClaim.challenge).toBe("registration-challenge");
    expect(() => store.claimCeremony(ceremony)).toThrow(
      "No matching passkey ceremony is pending."
    );

    store.releaseCeremony(firstClaim);
    expect(() => store.completeCeremony(firstClaim, registration())).toThrow(
      "No matching passkey ceremony is pending."
    );
    const secondClaim = store.claimCeremony(ceremony);
    expect(secondClaim.challenge).toBe("registration-challenge");

    expect(() => store.completeCeremony(firstClaim, registration())).toThrow(
      "No matching passkey ceremony is pending."
    );
    store.releaseCeremony(firstClaim);
    expect(() => store.claimCeremony(ceremony)).toThrow(
      "No matching passkey ceremony is pending."
    );
    store.completeCeremony(secondClaim, registration());
    expect(() => store.getCeremonyChallenge(ceremony)).toThrow(
      "No matching passkey ceremony is pending."
    );
  });
});
