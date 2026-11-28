import type { User } from '../types';

export const IDENTITY_SYNC_DELAYED = 'sync_delayed';

export function mergeVerifiedSchoolScope(previous: User | null, refreshed: User): User {
  if (!previous || previous.id !== refreshed.id) return refreshed;
  return {
    ...refreshed,
    ...(previous.linkedChildrenIds !== undefined
      ? { linkedChildrenIds: previous.linkedChildrenIds }
      : {}),
    ...(previous.assignedClassIds !== undefined
      ? { assignedClassIds: previous.assignedClassIds }
      : {}),
  };
}

export function isConfirmedIdentityRevocation(error: unknown): boolean {
  if (!(error instanceof Error)) return false;
  const code = (error as Error & { code?: unknown }).code;
  return error.message === 'account_not_approved' || code === 'account_not_approved';
}
