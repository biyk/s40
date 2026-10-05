Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,WindowsBase
$auto=[System.Windows.Automation.AutomationElement]
$root=$auto::RootElement
$all=$root.FindAll([System.Windows.Automation.TreeScope]::Children,[System.Windows.Automation.Condition]::TrueCondition)
"top children=$($all.Count)"
$steam=$null
for($i=0;$i -lt $all.Count;$i++){ $e=$all.Item($i); $n=$e.Current.Name; $c=$e.Current.ClassName; "win[$i] name=$n class=$c"; if($n -eq 'Steam' -or $c -eq 'SDL_app'){ if(-not $steam){$steam=$e} } }
if($steam){
  '=== walking Steam subtree (depth-limited) ==='
  $walker=[System.Windows.Automation.TreeWalker]::ControlViewWalker
  function Dump($el,$depth,$maxd,$countRef){
    if($depth -gt $maxd){return}
    if($countRef[0] -gt 250){return}
    $child=$walker.GetFirstChild($el)
    while($child -ne $null){
      $ct=$child.Current.ControlType.ProgrammaticName
      $nm=$child.Current.Name
      $cnt=$child.Current.ClassName
      ('  '*$depth)+ "$ct name='$nm' class=$cnt"
      $countRef[0]++
      Dump $child ($depth+1) $maxd $countRef
      $child=$walker.GetNextSibling($child)
    }
  }
  $cr=[int[]](0)
  Dump $steam 0 6 $cr
  "nodes=$($cr[0])"
} else { 'STEAM NOT FOUND via UIA' }
