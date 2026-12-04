# encoding: UTF-8
#
# This file is part of CPEE-TRANSFORMATION.
#
# CPEE-TRANSFORMATION is free software: you can redistribute it and/or modify
# it under the terms of the GNU Lesser General Public License as published by
# the Free Software Foundation, either version 3 of the License, or (at your
# option) any later version.
#
# CPEE-TRANSFORMATION is distributed in the hope that it will be useful, but
# WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
# FITNESS FOR A PARTICULAR PURPOSE. See the GNU Lesser General Public License
# for more details.
#
# You should have received a copy of the GNU Lesser General Public License
# along with CPEE-TRANSFORMATION (file LICENSE in the main directory). If not,
# see <http://www.gnu.org/licenses/>.

require_relative 'target'
require 'xml/smart'

module CPEE

  module Transformation

    module Source #{{{

      class CPEE
        attr_reader :tree, :start, :dataelements, :endpoints, :graph, :traces, :dir

         def initialize(text)
          @tree = Tree.new
          @start = nil
          @nids = []

          @dataelements = {}
          @endpoints = {}
          @graph = Graph.new

          extract_original(text)

          if @start.nil?
            @traces = Traces.new [[]]
          else
            @traces = Traces.new [[@start]]
          end
        end

        def id_find(nid)
          nid = 'g0' unless nid
          while @nids.include?(nid)
            nid.next!
          end
          @nids << nid
          nid
        end

        def dive(node,n1=nil,condition=nil,otherwise=false)
          if n1.nil?
            nid = id_find(node.attributes['id'] || node.attributes['eid'])
            n1 = @start = Node.new(self.object_id,nid,:startEvent,'',0,1)
          end
          if node.children.empty? || node.text_only?
            return n1
          end
          node.children.each do |ele|
            case ele.qname.name
              when 'loop'
                if ele.attributes['mode'] == 'pre_test'
                  nid = id_find(ele.attributes['eid'])
                  nx = Node.new(self.object_id,nid,:exclusiveGateway,nil,2,2)
                  @graph.add_node nx
                  @graph.add_link Link.new(n1.id, nx.id, condition, otherwise)

                  condition = nil
                  bn = dive ele, nx, ele.attributes['condition']

                  @graph.add_link Link.new(bn.id, nx.id)
                  n1 = nx
                else
                  nid = id_find(ele.attributes['eid'])
                  nx = Node.new(self.object_id,nid,:exclusiveGateway,nil,2,1)
                  @graph.add_node nx
                  @graph.add_link Link.new(n1.id, nx.id, condition, otherwise)
                  condition = nil

                  bn = dive ele, nx, ele.attributes['condition']

                  no = Node.new(self.object_id,nid + 'e',:exclusiveGateway,nil,1,2)
                  @graph.add_node no
                  @graph.add_link Link.new(bn.id, no.id)
                  @graph.add_link Link.new(no.id, nx.id, ele.attributes['condition'])
                  n1 = no
                end
              when 'call'
                nid = id_find(ele.attributes['id'])
                no = Node.new(self.object_id,nid,:task,ele.find("string(d:parameters/d:label)"),1,1)
                no.methods << ele.find("string(d:parameters/d:method)")
                no.endpoints << ele.attributes['endpoint']
                ele.find("d:parameters/d:arguments/d:*").each do |e|
                  no.arguments[e.qname.name] = e.text
                end
                if (sc = ele.find("d:code/d:*")).any?
                  no.script_type = 'application/x-ruby'
                  no.script = sc.map{|e| [e.qname.name,e.text] }.to_h
                end
                @graph.add_link Link.new(n1.id, no.id, condition, otherwise)
                condition = nil
                @graph.add_node no
                n1 = no
              when 'manipulate'
                nid = id_find(ele.attributes['id'])
                no = Node.new(self.object_id,nid,:scriptTask,ele.attributes['label'].to_s,1,1)
                no.script_type = 'application/x-ruby'
                no.script = ele.find("string(d:code)")
                @graph.add_link Link.new(n1.id, no.id, condition, otherwise)
                condition = nil
                @graph.add_node no
                n1 = no
              when 'parallel'
                bra = ele.find('d:parallel_branch')
                if bra.empty? && ele.find('d:*').length == 1
                  ### e.g. branches created in a loop: content is a sequence
                  n1 = dive_single(SingleParallel, ele, n1, condition, otherwise)
                  condition = nil
                  next
                end
                nid = id_find(ele.attributes['eid'])
                ns = Node.new(self.object_id,nid,:parallelGateway,nil,1,bra.length)
                ns.attributes[:wait] = ele.attributes['wait'] || -1
                ns.attributes[:cancel] = ele.attributes['cancel'] || 'last'
                @graph.add_link Link.new(n1.id, ns.id, condition, otherwise)
                condition = nil
                ne = Node.new(self.object_id,nid + 'e',:parallelGateway,nil,1,bra.length)
                @graph.add_node ns
                @graph.add_node ne
                bra.each do |br|
                  bn = dive br, ns
                  @graph.add_link Link.new(bn.id, ne.id)
                end
                n1 = ne
              when 'choose'
                nid = id_find(ele.attributes['eid'])
                bra = ele.find('d:alternative|d:otherwise')
                ns = Node.new(self.object_id,nid,:exclusiveGateway,ele.attributes['label'],1,bra.length)
                @graph.add_link Link.new(n1.id, ns.id, condition, otherwise)
                condition = nil
                ne = Node.new(self.object_id,nid + 'e',:exclusiveGateway,nil,1,bra.length)
                @graph.add_node ns
                @graph.add_node ne
                bra.each do |br|
                  bn = dive br, ns, br.attributes['condition'], br.qname.name == 'otherwise'
                  if bn == ns
                    @graph.add_link Link.new(bn.id, ne.id, br.attributes['condition'], br.qname.name == 'otherwise')
                  else
                    @graph.add_link Link.new(bn.id, ne.id)
                  end
                end
                n1 = ne
              when 'parallel_branch'
                ### only reached when not a direct child of a parallel
                n1 = dive_single(SingleParallelBranch, ele, n1, condition, otherwise)
                condition = nil
              when 'escape'
                nid = id_find(ele.attributes['eid'])
                no = Node.new(self.object_id,nid,:break,'',1,1)
                @graph.add_link Link.new(n1.id, no.id, condition, otherwise)
                @graph.add_node no
                condition = nil
                n1 = no
              when 'terminate'
                nid = id_find(ele.attributes['eid'])
                no = Node.new(self.object_id,nid,:terminate,'',1,0)
                @graph.add_link Link.new(n1.id, no.id, condition, otherwise)
                @graph.add_node no
                condition = nil
                n1 = no
            end
          end
          n1
        end
        private :dive

        ### open marker, content as a sequence, close marker
        def dive_single(klass,ele,n1,condition,otherwise)
          attrs = {}
          ele.attributes.each { |a| attrs[a.qname.name] = a.value unless a.qname.name == 'eid' }
          nid = id_find(ele.attributes['eid'])
          ns = klass.new(self.object_id,nid,true,attrs)
          @graph.add_node ns
          @graph.add_link Link.new(n1.id, ns.id, condition, otherwise)
          bn = dive ele, ns
          ne = klass.new(self.object_id,nid + 'e',false)
          @graph.add_node ne
          @graph.add_link Link.new(bn.id, ne.id)
          ne
        end
        private :dive_single

        def extract_original(text)
          doc = XML::Smart::string(text)
          doc.register_namespace :d, 'http://cpee.org/ns/description/1.0'
          # a model (root description) or a testset, which contains it
          root = doc.find('//d:description').first || doc.root
          # layout direction of the cockpit theme: an attribute of a testset. for a
          # model the engine sets dir, old testsets have it as well
          dir = doc.find('string(/*[local-name()="testset"]/*[local-name()="attributes"]/*[local-name()="theme_direction"])')
          dir = root.attributes['dir'] if dir.empty?
          @dir = dir == 'lr' ? 'lr' : 'td'
          bn = dive(root)
          ne = Node.new(self.object_id,Digest::MD5.hexdigest(Kernel::rand().to_s),:endEvent,'',1,0)
          @graph.add_node ne
          @graph.add_link Link.new(bn.id, ne.id)
        end

      end

    end #}}}

    module Target #{{{

      class CPEE < Default

        def generate
          @nids = []
          @eid = 0
          res = XML::Smart.string("<description xmlns='http://cpee.org/ns/description/1.0' xmlns:a='http://cpee.org/ns/annotation/1.0'/>")
          res.register_namespace 'd', 'http://cpee.org/ns/description/1.0'
          res.register_namespace 'a', 'http://cpee.org/ns/annotation/1.0'
          generate_in_list(@tree,res.root)
          res.to_s
        end

        private
          ### open: everything up to the close marker goes inside
          def print_single(name,node,res)
            if node.open?
              res.add(name, node.attributes.merge('a:alt_id' => node.id, 'eid' => "e#{(@eid += 1)}"))
            else
              res.parent
            end
          end
          def print_SingleParallel(node,res)
            print_single('parallel',node,res)
          end
          def print_SingleParallelBranch(node,res)
            print_single('parallel_branch',node,res)
          end

          def print_Break(node,res)
            res.add('escape', 'a:alt_id' => node.id)
            res
          end

          def print_Terminate(node,res)
            res.add('terminate', 'a:alt_id' => node.id)
            res
          end

          def print_Loop(node,res)
            eid = "e#{(@eid += 1)}"
            if node.sub.length == 2 && node.sub[1].condition.empty? && ((node.sub[1].length == 1 && node.sub[1][0].class.name.gsub(/\w+:+/,'') == 'Break') ||  node.sub[1].length == 0)
              s1 = res.add('loop', 'mode' => node.mode, 'condition' => node.sub[0].condition.empty? ? 'true' : node.sub[0].condition.join(' && '), 'a:alt_id' => node.id, 'eid' => eid)
              s1.attributes['language'] = node.sub[0].condition_type unless node.sub[0].condition_type.nil?
              node.sub[0].attributes.each do |k,v|
                s1.attributes[k] = v
              end
              generate_in_list(node.sub[0],s1)
            else
              if node.sub.length == 1
                s1 = res.add('loop', 'mode' => node.mode, 'condition' => node.sub[0].condition.empty? ? 'true' : node.sub[0].condition.join(' && '), 'eid' => eid)
                generate_in_list(node.sub[0],s1)
              else
                ### the choose over all alternatives decides (escape), so loop forever
                s1 = res.add('loop', 'mode' => node.mode, 'condition' => 'true', 'eid' => eid)
                print_Conditional(node,s1)
              end
            end
            res
          end

          def print_Node(node,res)
            ### make sure nids are not duplicate
            nid = "a#{node.niceid}"
            nic = node.niceid
            while @nids.include?(nid)
              nid = "a#{nic += 1}"
            end
            @nids << nid
            ###
            if node.endpoints.empty? && ((!node.script.nil? && node.script.strip != '') || node.type == :scriptTask)
              n = res.add('d:manipulate', 'id' => nid, 'a:alt_id' => node.id)
              n.attributes['label'] = node.label.gsub(/"/,"\\\"")
              nc = n.add('d:code',node.script)
              nc.attributes['output'] = node.script_var unless node.script_var.nil?
              nc.attributes['language'] = node.script_type unless node.script_type.nil?
            else
              n   = res.add('d:call', 'id' => nid, 'endpoint' => node.endpoints.join(','), 'a:alt_id' => node.id)
              p   = n.add('d:parameters')
                    p.add('d:label',"#{node.label}")
                    p.add('d:method',node.methods.join(',') || 'post')
              par = p.add('d:arguments')
              node.arguments.each do |k,v|
                par.add(k,v)
              end
              if !node.script.nil? && ((node.script.is_a?(String) && node.script.strip != '') ||  node.script.is_a?(Hash))
                y = n.add('d:code')
                if node.script.is_a?(String)
                  x = y.add('d:finalize',node.script)
                  x.attributes['output'] = node.script_var unless node.script_var.nil?
                  x.attributes['language'] = node.script_type unless node.script_type.nil?
                else
                  node.script.each do |k,v|
                    x = y.add('d:' + k,v)
                    x.attributes['output'] = node.script_var unless node.script_var.nil? || k == 'prepare'
                    x.attributes['language'] = node.script_type unless node.script_type.nil?
                  end
                end
              end
              n
            end
            res
          end

          def print_Parallel(node,res)
            eid = "e#{(@eid += 1)}"
            s1 = res.add('parallel','wait' => node.wait, 'cancel' => node.cancel, 'a:alt_id' => node.id, 'eid' => eid)
            node.sub.each do |branch|
              bid = "e#{(@eid += 1)}"
              s2 = s1.add('parallel_branch', 'eid' => bid)
              generate_in_list(branch,s2)
            end
            res
          end

          def print_Conditional(node,res)
            eid = "e#{(@eid += 1)}"
            s1 = res.add('d:choose', 'label' => node.respond_to?(:label) ? node.label : '', 'mode' => node.mode == :inclusive ? 'inclusive' : 'exclusive', 'a:alt_id' => node.id, 'eid' => eid)
            ### the otherwise is the explicit one, else the last branch without condition
            ### (keeps the order stable), compare by identity as empty branches are ==
            ow = node.sub.reverse.find{ |b| b.condition.empty? && b.otherwise } || node.sub.reverse.find{ |b| b.condition.empty? }
            node.sub.each do |branch|
              bid = "e#{(@eid += 1)}"
              s2 = if branch.condition.any?
                a = s1.add('d:alternative','condition' => branch.condition.join(' or '), 'eid' => bid)
                a.attributes['language'] = branch.condition_type unless branch.condition_type.nil?
                a
              elsif branch.equal?(ow)
                s1.add('d:otherwise', 'eid' => bid)
              else
                s1.add('d:alternative', 'condition' => '', 'eid' => bid)
              end
              branch.attributes.each do |k,v|
                s2.attributes[k] = v
              end
              generate_in_list(branch,s2)
            end
            if (x = s1.find('d:otherwise')).any?
              s1.add x
            end
            res
          end

      end

    end #}}}

  end

end
