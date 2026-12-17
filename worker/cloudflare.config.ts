import { bindings, defineConfig } from "cf/config";
import * as entrypoint from "./src/index.ts" with { type: "cf-worker" };

export default defineConfig({
	worker: {
		name: "moonbeam-api",
		compatibilityDate: "2026-10-06",
		entrypoint,
		domains: ["moonbeam-api.slooops.com"],
		env: {
			// RapidAPI key for AeroDataBox. Set it with:
			//   cf workers secrets update AERODATABOX_KEY --worker moonbeam-api
			AERODATABOX_KEY: bindings.secret(),
		},
	},
});
