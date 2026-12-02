import { runSwift } from './native-swift.mjs'

try {
  // One test at a time: the App tests share the main actor, and run together they starve each other's timed waits.
  await runSwift('test', { args: ['--no-parallel'] })
} catch (error) {
  console.error(error instanceof Error ? error.message : String(error))
  process.exitCode = 1
}
