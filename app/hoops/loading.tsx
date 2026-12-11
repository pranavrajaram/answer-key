import RouteLoadingSkeleton from '@/components/RouteLoadingSkeleton'

export default function Loading() {
  return (
    <RouteLoadingSkeleton
      title="Hoops"
      subtitle="Loading power rankings"
      showTabs={false}
      variant="stats"
    />
  )
}
