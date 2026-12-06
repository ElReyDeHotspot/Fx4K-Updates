import Link from "next/link";
import {Card,CardHeader,CardTitle,CardDescription,CardContent} from "@/components/ui/card";
import {Button} from "@/components/ui/button";
export function InseegoScanner(){
 return <Card><CardHeader><CardTitle>Cell Scanner unavailable</CardTitle><CardDescription>Cell Scanner is hidden until nearby-cell results are reliable on this model.</CardDescription></CardHeader><CardContent className="space-y-4"><p className="text-sm text-muted-foreground">See Cellular Information for your current connection, serving bands and signal readings.</p><Button asChild><Link href="/cellular/">Open Cellular Information</Link></Button></CardContent></Card>;
}
