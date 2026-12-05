// The map rectangle covered by the noitamap tiles (3 parts, 2024-08-12 capture), in world px.
// 100 % = the whole rectangle (black areas inside it included); explored cells outside it don't count.
import { CELL, CHUNK, parseKey, type FogGrid } from './fog';

const X0 = -53760, X1 = 53760, Y0 = -31744, Y1 = 41984;
const GX0 = X0 / CELL, GX1 = X1 / CELL, GY0 = Y0 / CELL, GY1 = Y1 / CELL; // cell range [GX0, GX1)

/** Number of fog cells that make up 100 % of the map. */
export const MAP_CELLS = (GX1 - GX0) * (GY1 - GY0);

/** Is fog cell (gx, gy) inside the map rectangle? */
export const inMap = (gx: number, gy: number) => gx >= GX0 && gx < GX1 && gy >= GY0 && gy < GY1;

/** Explored cells of a grid that lie inside the map rectangle. */
export function countInMap(grid: FogGrid): number {
  let n = 0;
  for (const [k, m] of grid) {
    const [cx, cy] = parseKey(k);
    const x = cx * CHUNK, y = cy * CHUNK;
    const whole = inMap(x, y) && inMap(x + CHUNK - 1, y + CHUNK - 1);
    for (let b = 0; b < m.length; b++) {
      const byte = m[b];
      if (!byte) continue;
      for (let j = 0; j < 8; j++) {
        if (!(byte & (1 << j))) continue;
        const i = b * 8 + j;
        if (whole || inMap(x + (i % CHUNK), y + Math.floor(i / CHUNK))) n++;
      }
    }
  }
  return n;
}
