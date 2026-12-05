"use client";
import {useState} from "react";
import {Button} from "@/components/ui/button";
import {Card,CardHeader,CardContent} from "@/components/ui/card";
export default function NetflixSpeedTest(){
 const [run,setRun]=useState(0);
 return <Card><CardHeader><h2 className="font-semibold">Netflix Fast.com</h2><p className="text-sm text-muted-foreground">Test this phone or computer's current connection against Netflix servers. The test runs here when you press the button and uses Internet data.</p></CardHeader><CardContent className="space-y-4"><div className="flex flex-wrap gap-3"><Button type="button" aria-expanded={run>0} aria-controls="netflix-speed-test" onClick={()=>setRun(n=>n+1)}>{run?"Restart Netflix Speed Test":"Netflix Fast.com - Client Speed Test"}</Button>{run>0&&<Button type="button" variant="outline" onClick={()=>setRun(0)}>Close test</Button>}</div>{run>0&&<div id="netflix-speed-test" className="space-y-3"><p className="text-sm text-muted-foreground">Results appear below inside Fast.com. Close test stops it; navigating away also closes the test.</p><iframe key={run} src="https://fast.com/" title="Netflix FAST.com Speed Test" referrerPolicy="no-referrer" className="block h-[700px] w-full rounded-lg border bg-white"/></div>}</CardContent></Card>;
}
