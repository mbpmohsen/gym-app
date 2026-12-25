import { useSyncExternalStore } from 'react'

export const plans = { basic: 'پایه', pro: 'حرفه‌ای', smart: 'هوشمند' } as const
export type Plan = keyof typeof plans

export function currentPlan(): Plan {
  if (!import.meta.env.VITE_DEMO) return 'smart'
  const value = new URLSearchParams(location.search).get('plan')
  return value === 'basic' || value === 'pro' ? value : 'smart'
}

export function selectPlan(plan: Plan) {
  const url = new URL(location.href)
  url.searchParams.set('plan', plan)
  history.replaceState(history.state, '', url)
  window.dispatchEvent(new Event('demo-plan'))
}

function subscribe(update: () => void) {
  if (!import.meta.env.VITE_DEMO) return () => {}
  window.addEventListener('demo-plan', update)
  window.addEventListener('popstate', update)
  return () => {
    window.removeEventListener('demo-plan', update)
    window.removeEventListener('popstate', update)
  }
}

export function usePlan() {
  const plan = useSyncExternalStore(subscribe, currentPlan)
  return { plan, smart: plan === 'smart', advanced: plan !== 'basic' }
}
