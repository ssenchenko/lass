<script lang="ts">
  import "../app.css";
  import favicon from "$lib/assets/favicon.svg";
  import { locales, localizeHref } from "$lib/paraglide/runtime";
  import { page } from "$app/state";

  let { children } = $props();
</script>

<svelte:head>
  <link rel="icon" href={favicon} />
</svelte:head>

<div style="display:none">
  {#each locales as locale (locale)}
    <a href={localizeHref(page.url.pathname, { locale })}>{locale}</a>
  {/each}
</div>

{@render children?.()}
