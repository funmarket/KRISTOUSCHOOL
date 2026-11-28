import type { AccountIdentityContext } from '../lib/appStateGuards';
import type { AccountRole, User } from '../types';
import type { SignInErrorCode, SignUpErrorCode } from '../i18n/authMessages';
import type { SignupRole } from '../lib/auth';

export interface SignupInput {
  username?: string;
  password: string;
  email?: string;
  phone?: string;
  fullName: string;
  requestedRole: SignupRole;
  staffId?: string;
  admissionId?: string;
}

export interface SignInOutcome {
  success: boolean;
  error?: string;
  errorCode?: SignInErrorCode;
}

export interface SignupOutcome {
  success: boolean;
  confirmationRequired?: boolean;
  secondaryPhoneVerificationRequired?: boolean;
  error?: string;
  errorCode?: SignUpErrorCode;
}

export interface IdentityContextType {
  currentUser: User | null;
  currentRole: AccountRole | null;
  isAuthenticated: boolean;
  isAuthLoading: boolean;
  authError: string | null;
  identityContext: AccountIdentityContext;
  getCurrentIdentity: () => AccountIdentityContext;
  patchCurrentUserAssignments: (
    userId: string,
    patch: { linkedChildrenIds?: string[]; assignedClassIds?: string[] },
  ) => void;
  login: (identifier: string, pass: string) => Promise<SignInOutcome>;
  signIn: (identifier: string, pass: string) => Promise<SignInOutcome>;
  signup: (input: SignupInput) => Promise<SignupOutcome>;
  register: (input: SignupInput) => Promise<SignupOutcome>;
  signUp: (input: SignupInput) => Promise<SignupOutcome>;
  logout: () => void;
  signOut: () => void;
  refreshCurrentUser: () => Promise<User | null>;
  refreshSession: () => Promise<User | null>;
  connectTelegram: () => Promise<{ linkUrl?: string; error?: string }>;
  telegramLinkNotice: 'success' | 'error' | null;
  dismissTelegramLinkNotice: () => void;
}
