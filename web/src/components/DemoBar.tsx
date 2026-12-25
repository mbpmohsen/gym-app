// Demo build only: simulate what the camera at the door would do.

import { useState } from 'react'
import { useNavigate, useLocation } from 'react-router'
import { DownloadIcon, DoorClosedIcon, DoorOpenIcon, ScanFaceIcon } from 'lucide-react'

import { plans, selectPlan, usePlan, type Plan } from '@/demo/plans'
import { Button } from '@/components/ui/button'

export function DemoBar() {
  const { plan, smart } = usePlan()
  const run = (fn: 'cameraEntry' | 'cameraExit' | 'unknownFace') => void import('@/demo/server').then((d) => d.demo[fn]())
  return (
    <>
    <div className="bg-card flex flex-wrap items-center gap-2 border-b px-8 py-3">
      <span className="text-muted-foreground text-xs">پلن نمایشی</span>
      {(Object.keys(plans) as Plan[]).map((id) => (
        <Button key={id} aria-pressed={id === plan} size="sm" variant={id === plan ? 'default' : 'outline'} onClick={() => selectPlan(id)}>
          {plans[id]}
        </Button>
      ))}
      {smart ? <>
      <span className="text-muted-foreground ms-3 text-xs">شبیه‌سازی دوربین</span>
      <Button size="sm" onClick={() => run('cameraEntry')}>
        <DoorOpenIcon />
        ورود یک عضو
      </Button>
      <Button size="sm" variant="secondary" onClick={() => run('cameraExit')}>
        <DoorClosedIcon />
        خروج یک عضو
      </Button>
      <Button size="sm" variant="secondary" onClick={() => run('unknownFace')}>
        <ScanFaceIcon />
        چهره‌ی ناشناس
      </Button>
      </> : <Button size="sm" variant="ghost" onClick={() => selectPlan('smart')}><ScanFaceIcon />امتحان تشخیص چهره</Button>}
      <Button className="ms-auto" size="sm" variant="ghost" asChild>
        <a href="https://github.com/mbpmohsen/gym-app/releases/latest" target="_blank" rel="noreferrer">
          <DownloadIcon />
          دانلود کامل و رایگان
        </a>
      </Button>
    </div>
    <Tour key={plan} plan={plan} />
    </>
  )
}

const tours = {
  basic: [
    ['/members', 'یک عضو نمونه را باز کنید و وضعیت اشتراک و پرداخت‌هایش را ببینید.'],
    ['/plans', 'تعرفه‌های جلسه‌ای و ماهانه را با هم مقایسه کنید.'],
    ['/', '«ورود دستی» را بزنید و یک عضو را برای ثبت ورود انتخاب کنید.'],
  ],
  pro: [
    ['/dashboard', 'در نمودارهای پایین صفحه ساعت‌های شلوغ باشگاه را پیدا کنید.'],
    ['/reports?r=revenue', 'بازه زمانی گزارش درآمد را تغییر بدهید و جمع پرداخت‌ها را ببینید.'],
    ['/shifts', 'ساعت شروع و پایان یک سانس را بررسی کنید.'],
  ],
  smart: [
    ['/', 'بالای صفحه «ورود یک عضو» را بزنید و ورود جدید را در پذیرش ببینید.'],
    ['/', '«چهره‌ی ناشناس» را بزنید و کارت جدید را در بخش نیاز به بررسی باز کنید.'],
    ['/settings', 'در بخش صدای اعلام، صدای خوشامدگویی را امتحان کنید.'],
  ],
} as const

function Tour({ plan }: { plan: Plan }) {
  const navigate = useNavigate()
  const { pathname, search } = useLocation()
  const [index, setIndex] = useState(0)
  const steps = tours[plan]
  function go(i: number) {
    setIndex(i)
    if (steps[i]) navigate(steps[i][0])
  }
  if (!steps[index]) return (
    <Button size="sm" variant="link" className="mx-5" onClick={() => go(0)}>شروع دوباره راهنما</Button>
  )
  const [target, hint] = steps[index]
  return (
    <div className="bg-primary/5 flex flex-wrap items-center gap-2 px-8 py-3 text-sm">
      <strong className="text-primary">راهنمای {plans[plan]} · {['۱','۲','۳'][index]} از ۳</strong>
      <span className="flex-1 basis-60" aria-live="polite">{hint}</span>
      {index > 0 && <Button size="sm" variant="ghost" onClick={() => go(index - 1)}>قبلی</Button>}
      {pathname + search !== target
        ? <Button size="sm" onClick={() => go(index)}>رفتن به این مرحله</Button>
        : <Button size="sm" onClick={() => go(index + 1)}>{index === steps.length - 1 ? 'پایان' : 'مرحله بعد'}</Button>}
      <Button size="sm" variant="ghost" onClick={() => setIndex(-1)}>بستن راهنما</Button>
    </div>
  )
}
