import type { Confidence } from './types';

export const CONF: Confidence[] = ['unknown', 'guess', 'likely', 'sure'];
export const CONF_COLOR: Record<Confidence, string> = {
  unknown: '#7d6e78', guess: '#ff8a3d', likely: '#5fd3ff', sure: '#8dff6a',
};
