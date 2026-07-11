import { render } from "svelte/server";
import { describe, expect, it } from "vitest";
import Page from "./+page.svelte";

describe("/+page.svelte", () => {
  it("renders the main heading", () => {
    const { body } = render(Page);
    expect(body).toContain("Welcome to SvelteKit");
  });
});
