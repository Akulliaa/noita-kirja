<script lang="ts">
  // A number that counts up from 0 to its value (eased), after an optional delay.
  import { onMount } from 'svelte';
  import { reducedMotion } from '../lib/fx';

  let { value, format, delay = 0, duration = 1400 }:
    { value: number; format: (v: number) => string; delay?: number; duration?: number } = $props();
  let shown = $state(0);

  onMount(() => {
    if (reducedMotion()) { shown = value; return; }
    const start = performance.now() + delay;
    let raf = 0;
    const step = (now: number) => {
      const k = Math.min(1, Math.max(0, (now - start) / duration));
      shown = value * (1 - Math.pow(1 - k, 3));
      if (k < 1) raf = requestAnimationFrame(step);
    };
    raf = requestAnimationFrame(step);
    return () => cancelAnimationFrame(raf);
  });
</script>

<span>{format(shown)}</span>
