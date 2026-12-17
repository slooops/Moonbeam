// Moonbeam's flight schedule lookup.
//
// GET /flights?flight=UA123&date=2026-12-20
//
// Keeps the AeroDataBox key off the phone and passes AeroDataBox's JSON
// through unchanged, so the app decodes it with the same code it uses for the
// direct API. Responses are cached so repeat lookups don't spend API quota.

interface Env {
	AERODATABOX_KEY?: string;
}

const FLIGHT = /^(?:[A-Z]{3}|[A-Z0-9]{2})[0-9]{1,4}[A-Z]?$/;
const DATE = /^\d{4}-\d{2}-\d{2}$/;

/** Found schedules rarely change; misses are retried sooner. */
const FOUND_TTL = 6 * 60 * 60;
const MISSING_TTL = 10 * 60;

function json(body: unknown, status: number, maxAge = 0): Response {
	return new Response(JSON.stringify(body), {
		status,
		headers: {
			"content-type": "application/json; charset=utf-8",
			"cache-control": maxAge > 0 ? `public, max-age=${maxAge}` : "no-store",
		},
	});
}

/** Dates more than a day in the past or a year ahead aren't real lookups. */
function isReasonableDate(day: string): boolean {
	const time = Date.parse(`${day}T00:00:00Z`);
	if (Number.isNaN(time)) return false;
	const now = Date.now();
	return time > now - 2 * 86_400_000 && time < now + 366 * 86_400_000;
}

async function lookUp(flight: string, day: string, env: Env): Promise<Response> {
	// "unset" is the placeholder the Worker was first deployed with.
	if (!env.AERODATABOX_KEY || env.AERODATABOX_KEY === "unset") {
		return json({ error: "Flight lookup isn't configured yet." }, 503);
	}

	const upstream = await fetch(
		`https://aerodatabox.p.rapidapi.com/flights/number/${flight}/${day}?dateLocalRole=Departure`,
		{
			headers: {
				"X-RapidAPI-Key": env.AERODATABOX_KEY,
				"X-RapidAPI-Host": "aerodatabox.p.rapidapi.com",
				accept: "application/json",
			},
		},
	);

	// AeroDataBox answers 204 or 404 when it has no such flight that day.
	if (upstream.status === 204 || upstream.status === 404) {
		return json({ error: "No flight found." }, 404, MISSING_TTL);
	}
	if (upstream.status === 429) {
		return json({ error: "Too many lookups right now. Try again shortly." }, 429);
	}
	if (!upstream.ok) {
		return json({ error: "The flight service didn't answer." }, 502);
	}

	const flights: unknown = await upstream.json();
	if (!Array.isArray(flights) || flights.length === 0) {
		return json({ error: "No flight found." }, 404, MISSING_TTL);
	}
	return json(flights, 200, FOUND_TTL);
}

export default {
	async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
		const url = new URL(request.url);
		if (request.method !== "GET") {
			return json({ error: "Method not allowed." }, 405);
		}
		if (url.pathname !== "/flights") {
			return json({ error: "Not found." }, 404);
		}

		const flight = (url.searchParams.get("flight") ?? "").toUpperCase().replace(/\s+/g, "");
		const day = url.searchParams.get("date") ?? "";
		if (!FLIGHT.test(flight) || !DATE.test(day) || !isReasonableDate(day)) {
			return json({ error: "Expected a flight number like UA123 and a date like 2026-12-20." }, 400);
		}

		// Cache on the normalized query only, so equivalent requests share one entry.
		const cacheKey = new Request(`https://moonbeam-api.cache/flights/${flight}/${day}`);
		const cache = caches.default;
		const cached = await cache.match(cacheKey);
		if (cached) return cached;

		const response = await lookUp(flight, day, env);
		if (response.headers.get("cache-control")?.startsWith("public")) {
			ctx.waitUntil(cache.put(cacheKey, response.clone()));
		}
		return response;
	},
};
