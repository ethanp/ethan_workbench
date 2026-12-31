// A file held with macOS's O_EXLOCK, which the kernel releases with the
// process, so a killed one never leaves it taken.
import { constants } from 'node:fs';
import { open } from 'node:fs/promises';

// Node does not name O_EXLOCK.
const exclusiveWithoutWaiting = constants.O_NONBLOCK | 0x20;

/** The handle holding [path]'s lock, or null when another holds it. */
export async function openLocked(path, flags) {
  try {
    return await open(path, flags | exclusiveWithoutWaiting);
  } catch (error) {
    if (error.code === 'EAGAIN') return null;
    throw error;
  }
}
