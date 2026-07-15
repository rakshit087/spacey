<script>
  import { onMount } from "svelte";
  import { mountPlantScene } from "../scene/plant-scene.js";

  let { xp, night, visible } = $props();
  let container;
  let canvas;
  let renderer;

  onMount(() => {
    renderer = mountPlantScene(canvas, container);
    renderer.update({ xp, night, visible });
    return () => renderer.destroy();
  });

  $effect(() => {
    renderer?.update({ xp, night, visible });
  });
</script>

<section class:selected={visible} class="pane">
  <div bind:this={container} class="plant-well">
    <canvas bind:this={canvas} aria-label="Your plant"></canvas>
  </div>
</section>
