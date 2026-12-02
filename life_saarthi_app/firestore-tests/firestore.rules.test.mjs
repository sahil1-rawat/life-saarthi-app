
import {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} from '@firebase/rules-unit-testing';

import {
  doc,
  collection,
  getDoc,
  getDocs,
  setDoc,
  deleteDoc,
  serverTimestamp,
  Timestamp,
} from 'firebase/firestore';

import { readFileSync } from 'node:fs';

import {
  before,
  beforeEach,
  after,
  test,
} from 'node:test';

const PROJECT_ID = 'demo-life-saarthi';

const USER_A = 'user_A';
const USER_B = 'user_B';

const TASK_PATH = `users/${USER_A}/tasks/task_001`;
const NEW_TASK_PATH = `users/${USER_A}/tasks/task_002`;

const MUTATION_1 = 'a'.repeat(32);
const MUTATION_2 = 'b'.repeat(32);
const MUTATION_3 = 'c'.repeat(32);

const CREATED_AT = Timestamp.fromDate(
  new Date('2026-01-01T10:00:00Z'),
);

let testEnv;

// ========================================
// Test data factories
// ========================================

function activeTask(overrides = {}) {
  return {
    title: 'Test task',
    description: 'Security testing',
    priority: 'medium',
    status: 'pending',

    createdAt: CREATED_AT,
    dueDate: null,
    completedAt: null,

    revision: 1,
    mutationId: MUTATION_1,
    isDeleted: false,
    updatedAt: serverTimestamp(),
    schemaVersion: 1,

    ...overrides,
  };
}

function updatedTask(overrides = {}) {
  return activeTask({
    revision: 2,
    mutationId: MUTATION_2,
    ...overrides,
  });
}

function deletedTask(overrides = {}) {
  return {
    revision: 2,
    mutationId: MUTATION_2,
    isDeleted: true,
    updatedAt: serverTimestamp(),
    schemaVersion: 1,

    ...overrides,
  };
}

// ========================================
// Authentication contexts
// ========================================

function verifiedUser(userId = USER_A) {
  return testEnv.authenticatedContext(
    userId,
    { email_verified: true },
  ).firestore();
}

function unverifiedUser() {
  return testEnv.authenticatedContext(
    USER_A,
    { email_verified: false },
  ).firestore();
}

function guest() {
  return testEnv
    .unauthenticatedContext()
    .firestore();
}

// ========================================
// Setup and cleanup
// ========================================

before(async () => {
  // Prevent accidental execution without
  // the local Firestore emulator.
  if (!process.env.FIRESTORE_EMULATOR_HOST) {
    throw new Error(
      'Start tests through Firebase emulators:exec.',
    );
  }

  testEnv = await initializeTestEnvironment({
    projectId: PROJECT_ID,

    firestore: {
      host: '127.0.0.1',
      port: 8080,

      rules: readFileSync(
        new URL('../firestore.rules', import.meta.url),
        'utf8',
      ),
    },
  });
});

beforeEach(async () => {
  await testEnv.clearFirestore();

  // Seed a known task for each independent test.
  await testEnv.withSecurityRulesDisabled(
    async (context) => {
      const db = context.firestore();

      await setDoc(
        doc(db, TASK_PATH),
        activeTask(),
      );
    },
  );
});

after(async () => {
  if (testEnv) {
    await testEnv.cleanup();
  }
});

// ========================================
// Authentication and ownership
// ========================================

test('01: Verified owner can read own task', async () => {
  await assertSucceeds(
    getDoc(doc(verifiedUser(), TASK_PATH)),
  );
});

test('02: Verified owner can list own tasks', async () => {
  await assertSucceeds(
    getDocs(
      collection(
        verifiedUser(),
        `users/${USER_A}/tasks`,
      ),
    ),
  );
});

test('03: Unauthenticated read is denied', async () => {
  await assertFails(
    getDoc(doc(guest(), TASK_PATH)),
  );
});

test('04: Unverified owner read is denied', async () => {
  await assertFails(
    getDoc(doc(unverifiedUser(), TASK_PATH)),
  );
});

test('05: Cross-user read is denied', async () => {
  await assertFails(
    getDoc(doc(verifiedUser(USER_B), TASK_PATH)),
  );
});

test('06: Cross-user update is denied', async () => {
  await assertFails(
    setDoc(
      doc(verifiedUser(USER_B), TASK_PATH),
      updatedTask(),
    ),
  );
});

test('07: Unverified owner create is denied', async () => {
  await assertFails(
    setDoc(
      doc(unverifiedUser(), NEW_TASK_PATH),
      activeTask(),
    ),
  );
});

test('08: Unauthenticated create is denied', async () => {
  await assertFails(
    setDoc(
      doc(guest(), NEW_TASK_PATH),
      activeTask(),
    ),
  );
});

test('09: Cross-user create is denied', async () => {
  await assertFails(
    setDoc(
      doc(verifiedUser(USER_B), NEW_TASK_PATH),
      activeTask(),
    ),
  );
});

// ========================================
// Task creation and schema validation
// ========================================

test('10: Verified owner can create a valid task', async () => {
  await assertSucceeds(
    setDoc(
      doc(verifiedUser(), NEW_TASK_PATH),
      activeTask(),
    ),
  );
});

test('11: Initial revision greater than 1 is denied', async () => {
  await assertFails(
    setDoc(
      doc(verifiedUser(), NEW_TASK_PATH),
      activeTask({ revision: 2 }),
    ),
  );
});

test('12: Missing required field is denied', async () => {
  const data = activeTask();

  delete data.title;

  await assertFails(
    setDoc(doc(verifiedUser(), NEW_TASK_PATH), data),
  );
});

test('13: Invalid priority is denied', async () => {
  await assertFails(
    setDoc(
      doc(verifiedUser(), NEW_TASK_PATH),
      activeTask({ priority: 'urgent' }),
    ),
  );
});

test('14: Invalid status is denied', async () => {
  await assertFails(
    setDoc(
      doc(verifiedUser(), NEW_TASK_PATH),
      activeTask({ status: 'unknown' }),
    ),
  );
});

test('15: Unexpected document field is denied', async () => {
  await assertFails(
    setDoc(
      doc(verifiedUser(), NEW_TASK_PATH),
      activeTask({ unexpectedField: true }),
    ),
  );
});

test('16: Client-controlled updatedAt is denied', async () => {
  await assertFails(
    setDoc(
      doc(verifiedUser(), NEW_TASK_PATH),
      activeTask({ updatedAt: CREATED_AT }),
    ),
  );
});

test('17: Invalid mutation ID is denied', async () => {
  await assertFails(
    setDoc(
      doc(verifiedUser(), NEW_TASK_PATH),
      activeTask({ mutationId: 'invalid-id' }),
    ),
  );
});

// ========================================
// Revision and update validation
// ========================================

test('18: Valid next revision is accepted', async () => {
  await assertSucceeds(
    setDoc(
      doc(verifiedUser(), TASK_PATH),
      updatedTask({ priority: 'high' }),
    ),
  );
});

test('19: Stale revision is denied', async () => {
  await assertFails(
    setDoc(
      doc(verifiedUser(), TASK_PATH),
      updatedTask({ revision: 1 }),
    ),
  );
});

test('20: Skipped revision is denied', async () => {
  await assertFails(
    setDoc(
      doc(verifiedUser(), TASK_PATH),
      updatedTask({ revision: 4 }),
    ),
  );
});

test('21: Changing original createdAt is denied', async () => {
  await assertFails(
    setDoc(
      doc(verifiedUser(), TASK_PATH),
      updatedTask({
        createdAt: Timestamp.fromMillis(1000),
      }),
    ),
  );
});

test('22: Reusing the current mutation ID is denied', async () => {
  await assertFails(
    setDoc(
      doc(verifiedUser(), TASK_PATH),
      updatedTask({ mutationId: MUTATION_1 }),
    ),
  );
});

// ========================================
// Deletion and resurrection protection
// ========================================

test('23: Valid tombstone update is accepted', async () => {
  await assertSucceeds(
    setDoc(
      doc(verifiedUser(), TASK_PATH),
      deletedTask(),
    ),
  );
});

test('24: Tombstone containing task content is denied', async () => {
  await assertFails(
    setDoc(
      doc(verifiedUser(), TASK_PATH),
      deletedTask({ title: 'Deleted task content' }),
    ),
  );
});

test('25: Physical deletion is denied', async () => {
  await assertFails(
    deleteDoc(doc(verifiedUser(), TASK_PATH)),
  );
});

test('26: Deleted task resurrection is denied', async () => {
  const taskRef = doc(verifiedUser(), TASK_PATH);

  await assertSucceeds(
    setDoc(taskRef, deletedTask()),
  );

  await assertFails(
    setDoc(
      taskRef,
      activeTask({
        revision: 3,
        mutationId: MUTATION_3,
      }),
    ),
  );
});

test('27: Creating a new tombstone is denied', async () => {
  await assertFails(
    setDoc(
      doc(verifiedUser(), NEW_TASK_PATH),
      deletedTask({ revision: 1 }),
    ),
  );
});

// ========================================
// Default deny policy
// ========================================

test('28: Unknown collection access is denied', async () => {
  await assertFails(
    setDoc(
      doc(
        verifiedUser(),
        `users/${USER_A}/unknown/item_001`,
      ),
      { value: 'unauthorized' },
    ),
  );
});
