#!/usr/bin/env node
/**
 * Sends a sample push notification to every phone signed in to the RPC app
 * as staff, agent, vendor or admin. Those phones join the "rpc_staff_test"
 * topic after allowing notifications (lib/core/push/push_service.dart).
 * Use it to check that push works; no RPC server change is needed.
 *
 * Run from the mobile_app folder:
 *
 *   node tool/push_test/send_sample_push.cjs                 "Push notifications are working"
 *   node tool/push_test/send_sample_push.cjs lead            "New lead assigned"
 *   node tool/push_test/send_sample_push.cjs lead <leadId>   ...tapping it opens that lead
 *   node tool/push_test/send_sample_push.cjs list            all samples
 *
 * It signs in with your Firebase CLI login (`firebase login`) and sends to the
 * project in firebase.json. Put the app in the background to see the banner:
 * while the app is open, the phone does not show one.
 */
const { execSync } = require("child_process");
const fs = require("fs");
const path = require("path");

const TOPIC = "rpc_staff_test";
const ANDROID_CHANNEL = "rpc_alerts"; // created in MainActivity.kt

// Each sample looks like a real RPC notification. `category` / `recordType`
// decide the screen a tap opens (AppNotification.appRoute); with no record id
// the tap opens the Notifications list, except dispatch and payment.
const SAMPLES = {
  test: {
    title: "Push notifications are working",
    body: "This is a sample from RPC Builders Supply. Tap to open your notifications.",
    data: { category: "system" },
  },
  lead: {
    title: "New lead assigned",
    body: "Ravi Kumar (Tambaram, Chennai) is asking for 500 bags of OPC cement. Assigned to you.",
    data: { category: "lead", recordType: "lead" },
  },
  rfq: {
    title: "RFQ approved",
    body: "RFQ-1048 for Sri Balaji Constructions was approved and is ready to become an order.",
    data: { category: "rfq", recordType: "rfq" },
  },
  order: {
    title: "New order received",
    body: "ORD-2051: 12 tonnes of TMT steel for Green Homes, Porur. ₹8,40,000.",
    data: { category: "order", recordType: "order" },
  },
  dispatch: {
    title: "Dispatch on the way",
    body: "Vehicle TN 09 AB 1234 left the yard with ORD-2051 for Porur.",
    data: { category: "dispatch", recordType: "dispatch" },
  },
  payment: {
    title: "Payment received",
    body: "₹1,25,000 received from Sri Balaji Constructions against ORD-2051.",
    data: { category: "payment", recordType: "payment" },
  },
  reminder: {
    title: "Follow-up reminder",
    body: "Call Ravi Kumar at 4:00 PM about the cement quotation.",
    data: { category: "reminder" },
  },
};

function projectId() {
  const file = path.resolve(__dirname, "../../firebase.json");
  if (!fs.existsSync(file)) {
    throw new Error("firebase.json not found: run `flutterfire configure` in mobile_app first.");
  }
  const dart = JSON.parse(fs.readFileSync(file, "utf8")).flutter?.platforms?.dart || {};
  const id = Object.values(dart)[0]?.projectId;
  if (!id) throw new Error("No Firebase project in firebase.json.");
  return id;
}

/** An OAuth token from the Firebase CLI login. */
async function accessToken() {
  let root;
  try {
    root = execSync("npm root -g", { encoding: "utf8" }).trim();
  } catch {
    throw new Error("npm was not found.");
  }
  const lib = path.join(root, "firebase-tools", "lib");
  if (!fs.existsSync(path.join(lib, "auth.js"))) {
    throw new Error("The Firebase CLI is not installed: npm install -g firebase-tools");
  }
  const auth = require(path.join(lib, "auth.js"));
  const scopes = require(path.join(lib, "scopes.js"));
  const account = auth.getGlobalDefaultAccount();
  if (!account?.tokens?.refresh_token) {
    throw new Error("Not signed in to Firebase: run `firebase login` first.");
  }
  const token = await auth.getAccessToken(account.tokens.refresh_token, [scopes.CLOUD_PLATFORM]);
  return { token: token.access_token, email: account.user?.email };
}

async function main() {
  const [name = "test", recordId] = process.argv.slice(2);
  if (name === "list" || name === "--help" || name === "-h") {
    console.log("Samples:");
    for (const [key, s] of Object.entries(SAMPLES)) console.log(`  ${key.padEnd(9)} ${s.title}`);
    console.log("\nnode tool/push_test/send_sample_push.cjs <sample> [recordId]");
    return;
  }
  const sample = SAMPLES[name];
  if (!sample) {
    throw new Error(`Unknown sample "${name}". Try: ${Object.keys(SAMPLES).join(", ")}`);
  }

  const project = projectId();
  const { token, email } = await accessToken();
  const data = { ...sample.data, ...(recordId ? { recordId } : {}) };
  const message = {
    topic: TOPIC,
    notification: { title: sample.title, body: sample.body },
    data,
    android: { priority: "HIGH", notification: { channel_id: ANDROID_CHANNEL, sound: "default" } },
    apns: { payload: { aps: { sound: "default" } } },
  };

  const res = await fetch(`https://fcm.googleapis.com/v1/projects/${project}/messages:send`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
      "x-goog-user-project": project,
    },
    body: JSON.stringify({ message }),
  });
  const body = await res.json().catch(() => ({}));
  if (!res.ok) {
    const reason = body.error?.message || res.statusText;
    let hint = "";
    if (res.status === 403) {
      hint = `\nCheck that ${email || "this account"} can manage project ${project}, and that the`
        + "\n\"Firebase Cloud Messaging API\" is enabled in Google Cloud for it.";
    }
    throw new Error(`Firebase refused the message (${res.status}): ${reason}${hint}`);
  }
  console.log(`Sent "${sample.title}" to the RPC app (topic ${TOPIC}, project ${project}).`);
  console.log("Phones signed in as staff show it within a few seconds (app in the background).");
}

main().catch((err) => {
  console.error(`\n${err.message}`);
  process.exit(1);
});
